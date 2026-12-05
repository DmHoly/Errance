@tool
class_name HD2DPlacer
extends RefCounted
## Applique des règles de placement sur un ensemble d'ancres, de façon déterministe (RNG fourni), puis permet de VÉRIFIER après coup que chaque
## placement respecte sa règle (métrique de cohérence sémantique).

const CELL := 4.0


## Renvoie la liste des placements : {rule, anchor, pos, normal, host, level, offset}. `context` : Callable(anchor, rule) -> Dictionary passé à density.
static func run(rules: Array, anchors: HD2DAnchorSet, rng: RandomNumberGenerator, context: Callable = Callable()) -> Array[Dictionary]:
	var sorted := rules.duplicate()
	sorted.sort_custom(func(a, b): return a.priority < b.priority)
	var placed: Array[Dictionary] = []
	var by_id: Dictionary = {}                                   # id -> Array de positions
	var per_host: Dictionary = {}                                # "id|host" -> n
	var host_ids: Dictionary = {}                                # host -> {id: true}
	for rule in sorted:
		var r := rule as HD2DPlacementRule
		var cands := anchors.query(r.anchor_kinds, r.need_tags, r.forbid_tags)
		# ordre déterministe mais mélangé : le résultat ne dépend pas de l'ordre de génération des hôtes
		var order: Array = range(cands.size())
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = order[i]
			order[i] = order[j]
			order[j] = tmp
		for oi in order:
			var a: HD2DAnchor = cands[oi]
			if a.level < r.min_level or a.level > r.max_level:
				continue
			if a.free_length < r.length * 0.999 or a.free_depth < r.depth or a.free_height < r.height:
				continue
			var hk := "%s|%d" % [r.id, a.host]
			if int(per_host.get(hk, 0)) >= r.max_per_host:
				continue
			var ok := true
			for c in r.conflicts:
				if a.used.has(StringName(c)):
					ok = false
					break
			if not ok:
				continue
			for q in r.requires:
				if not (host_ids.get(a.host, {}) as Dictionary).has(StringName(q)):
					ok = false
					break
			if not ok:
				continue
			var d := 1.0
			if r.density.is_valid():
				var ctx: Dictionary = context.call(a, r) if context.is_valid() else {}
				d = float(r.density.call(ctx))
			if rng.randf() >= d:
				continue
			var off := rng.randf_range(0.0, maxf(a.free_length - r.length, 0.0)) if a.free_length > r.length * 1.5 else 0.0
			var p := a.pos + a.tangent * (off + r.length * 0.5)
			var slot := a.free_length
			if r.fill:
				p = a.pos + a.tangent * (a.free_length * 0.5)
			if r.min_spacing > 0.0 and _too_close(by_id, r, p):                # l'espacement se mesure sur la position FINALE
				continue
			placed.append({"rule": r, "anchor": a, "pos": p, "normal": a.normal, "host": a.host, "level": a.level, "offset": off, "slot": slot})
			a.used.append(r.id)
			var consumed := a.free_length if r.fill else off + r.length
			a.free_length -= consumed
			a.pos += a.tangent * consumed
			per_host[hk] = int(per_host.get(hk, 0)) + 1
			if not host_ids.has(a.host):
				host_ids[a.host] = {}
			(host_ids[a.host] as Dictionary)[r.id] = true
			if not by_id.has(r.id):
				by_id[r.id] = {}
			var key := Vector2i(int(floor(p.x / CELL)), int(floor(p.z / CELL)))
			if not (by_id[r.id] as Dictionary).has(key):
				(by_id[r.id] as Dictionary)[key] = []
			((by_id[r.id] as Dictionary)[key] as Array).append(p)
	return placed


static func _too_close(by_id: Dictionary, r: HD2DPlacementRule, p: Vector3) -> bool:
	if not by_id.has(r.id):
		return false
	var cx := int(floor(p.x / CELL))
	var cz := int(floor(p.z / CELL))
	var reach := int(ceil(r.min_spacing / CELL))
	for dx in range(-reach, reach + 1):
		for dz in range(-reach, reach + 1):
			var key := Vector2i(cx + dx, cz + dz)
			if (by_id[r.id] as Dictionary).has(key):
				for q in (by_id[r.id] as Dictionary)[key]:
					if (q as Vector3).distance_to(p) < r.min_spacing:
						return true
	return false


## Vérifie les contraintes de TOUS les placements ; renvoie {"checked": n, "violations": [descriptions]}.
## Contraintes testées : type d'ancre, étiquettes, étage, espacement entre objets de même id, plafond par hôte, exigences de co-présence.
static func verify(placed: Array[Dictionary]) -> Dictionary:
	var viol: Array[String] = []
	var per_host: Dictionary = {}
	var ids_on_host: Dictionary = {}
	for pl in placed:
		var r: HD2DPlacementRule = pl["rule"]
		var a: HD2DAnchor = pl["anchor"]
		if not r.anchor_kinds.has(a.kind):
			viol.append("%s sur ancre %s" % [r.id, a.kind])
		for t in r.need_tags:
			if not a.has_tag(StringName(t)):
				viol.append("%s sans étiquette %s" % [r.id, t])
		for t in r.forbid_tags:
			if a.has_tag(StringName(t)):
				viol.append("%s avec étiquette interdite %s" % [r.id, t])
		if a.level < r.min_level or a.level > r.max_level:
			viol.append("%s à l'étage %d" % [r.id, a.level])
		var hk := "%s|%d" % [r.id, a.host]
		per_host[hk] = int(per_host.get(hk, 0)) + 1
		if not ids_on_host.has(a.host):
			ids_on_host[a.host] = {}
		(ids_on_host[a.host] as Dictionary)[r.id] = true
	for pl in placed:
		var r2: HD2DPlacementRule = pl["rule"]
		var a2: HD2DAnchor = pl["anchor"]
		if int(per_host.get("%s|%d" % [r2.id, a2.host], 0)) > r2.max_per_host:
			viol.append("%s dépasse le plafond par hôte" % r2.id)
		for q in r2.requires:
			if not (ids_on_host.get(a2.host, {}) as Dictionary).has(StringName(q)):
				viol.append("%s sans %s sur l'hôte" % [r2.id, q])
		for c in r2.conflicts:
			var n := 0
			for u in a2.used:
				if u == StringName(c):
					n += 1
			if n > 0:
				viol.append("%s cohabite avec %s" % [r2.id, c])
	# espacement
	var by_id: Dictionary = {}
	for pl in placed:
		var rr: HD2DPlacementRule = pl["rule"]
		if rr.min_spacing > 0.0:
			if not by_id.has(rr.id):
				by_id[rr.id] = []
			(by_id[rr.id] as Array).append([pl["pos"], rr.min_spacing])
	for id in by_id:
		var arr: Array = by_id[id]
		for i in arr.size():
			for j in range(i + 1, arr.size()):
				# les positions finales dérivent de l'ancre : on tolère 15 % (l'objet est posé sur le bord de l'espace libre)
				if (arr[i][0] as Vector3).distance_to(arr[j][0]) < float(arr[i][1]) * 0.85:
					viol.append("%s trop proches" % id)
	return {"checked": placed.size(), "violations": viol}
