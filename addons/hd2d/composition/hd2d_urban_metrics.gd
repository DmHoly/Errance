@tool
class_name HD2DUrbanMetrics
extends RefCounted
## Métriques de composition calculées sur les DONNÉES générées (volumes, placements), indépendantes du rendu : diversité architecturale, répétitivité,
## densité à hauteur d'homme, répartition en profondeur, cohérence sémantique. Génériques : aucune notion de biome. Valeurs normalisées 0..1.
## Seuils par défaut dans THRESHOLDS (nouvelles métriques de l'itération 7, documentées dans docs/VALIDATION.md).

const THRESHOLDS := {
	"arch_diversity": {"min": 0.55},
	"repetition": {"max": 0.30},
	"human_density": {"min": 0.35},
	"depth_balance": {"min": 0.55},
	"semantic_coherence": {"min": 0.98},
	"functional_diversity": {"min": 0.55},
	"scale_richness": {"min": 0.50},
}


## Entropie de Shannon normalisée (0 = un seul cas, 1 = répartition uniforme) d'un dictionnaire clé -> effectif.
static func norm_entropy(counts: Dictionary) -> float:
	var total := 0.0
	for k in counts:
		total += float(counts[k])
	if total <= 0.0 or counts.size() < 2:
		return 0.0
	var h := 0.0
	for k in counts:
		var p := float(counts[k]) / total
		if p > 0.0:
			h -= p * log(p)
	return h / log(float(counts.size()))


## Signature d'une silhouette : hauteur arrondie (par 2 unités), nombre de volumes, gabarit d'emprise.
static func silhouette_key(volumes: Array) -> String:
	var top := 0.0
	var fx := 0.0
	var fz := 0.0
	for v in volumes:
		top = maxf(top, ((v as Dictionary)["max"] as Vector3).y)
		var sz: Vector3 = ((v as Dictionary)["max"] as Vector3) - ((v as Dictionary)["min"] as Vector3)
		fx = maxf(fx, sz.x)
		fz = maxf(fz, sz.z)
	return "%d|%d|%d|%d" % [int(top / 3.0), volumes.size(), int(fx / 2.5), int(fz / 2.5)]


## Diversité architecturale : moyenne de (entropie des silhouettes, entropie des hauteurs, part de bâtiments multi-volumes, diversité des façades).
static func architectural_diversity(buildings: Array) -> Dictionary:
	var sil: Dictionary = {}
	var hts: Dictionary = {}
	var fac: Dictionary = {}
	var multi := 0
	for b in buildings:
		var vols: Array = (b as Dictionary)["volumes"]
		var k := silhouette_key(vols)
		sil[k] = int(sil.get(k, 0)) + 1
		var top := 0.0
		for v in vols:
			top = maxf(top, ((v as Dictionary)["max"] as Vector3).y)
			var fk := "%d/%d" % [int((v as Dictionary)["variant"]), int(float((v as Dictionary)["bay"]) * 4.0)]
			fac[fk] = int(fac.get(fk, 0)) + 1
		var hk := int(top / 4.0)
		hts[hk] = int(hts.get(hk, 0)) + 1
		if vols.size() >= 2:
			multi += 1
	var n := maxf(float(buildings.size()), 1.0)
	var e_sil := norm_entropy(sil)
	var e_h := norm_entropy(hts)
	var e_f := norm_entropy(fac)
	var m := float(multi) / n
	return {"silhouettes": sil.size(), "score": (e_sil + e_h + e_f + m) / 4.0, "multi_volume": m, "silhouette_entropy": e_sil, "height_entropy": e_h, "facade_entropy": e_f}


## Répétitivité : part de bâtiments dont la façade (variante, travée, étages, largeur arrondie) est identique à celle d'un voisin immédiat
## (même rangée, lot adjacent), + part de modules alignés à pas strictement constant. 0 = aucune répétition, 1 = tout se répète.
static func repetition(buildings: Array, placements: Array) -> Dictionary:
	var sorted := buildings.duplicate()
	sorted.sort_custom(func(a, b): return (a["row"] as int) * 1000.0 + (a["center"] as Vector2).y < (b["row"] as int) * 1000.0 + (b["center"] as Vector2).y if a["side"] == b["side"] else (a["side"] as float) < (b["side"] as float))
	var same := 0
	var pairs := 0
	for i in range(1, sorted.size()):
		var a: Dictionary = sorted[i - 1]
		var b: Dictionary = sorted[i]
		if a["row"] != b["row"] or a["side"] != b["side"]:
			continue
		pairs += 1
		var ka := _facade_key(a)
		if ka == _facade_key(b):
			same += 1
	var facade_rep := float(same) / maxf(float(pairs), 1.0)
	# pas régulier des modules d'un même type le long d'une même façade (hôte)
	var by: Dictionary = {}
	for pl in placements:
		var id := String((pl["rule"] as Object).get("id"))
		if id != "ac_unit" and id != "balcony" and id != "shopfront" and id != "poster":
			continue
		var key := "%s|%d|%d" % [id, int(pl["host"]), int(pl["level"])]
		if not by.has(key):
			by[key] = []
		(by[key] as Array).append(pl["pos"])
	var regular := 0
	var series := 0
	for key in by:
		var pts: Array = by[key]
		if pts.size() < 3:
			continue
		series += 1
		var ds: Array[float] = []
		for i in range(1, pts.size()):
			ds.append((pts[i] as Vector3).distance_to(pts[i - 1] as Vector3))
		var mean := 0.0
		for d in ds:
			mean += d
		mean /= ds.size()
		var dev := 0.0
		for d in ds:
			dev += absf(d - mean)
		if dev / ds.size() < 0.05 * mean:
			regular += 1
	var motif := float(regular) / maxf(float(series), 1.0)
	return {"score": 0.7 * facade_rep + 0.3 * motif, "facade_identical": facade_rep, "motif_periodic": motif}


static func _facade_key(b: Dictionary) -> String:
	var v: Dictionary = (b["volumes"] as Array)[0]
	var shaft: Dictionary = (b["volumes"] as Array)[maxi((b["volumes"] as Array).size() - 1, 0)]
	return "%d|%d|%d|%d" % [int(v["variant"]), int(shaft["variant"]), int(b["floors"]), int(float((b["half"] as Vector2).y) * 2.0)]


## Densité à hauteur d'homme : nombre de modules (hors toits) situés à moins de `radius` d'un point navigable et à moins de `max_h` du sol,
## rapporté à la longueur de parcours ; normalisé par une cible (modules par unité de longueur).
static func human_height_density(placements: Array, nav: PackedVector2Array, radius := 4.5, max_h := 3.6, target_per_unit := 2.2) -> Dictionary:
	var near := 0
	var ground_floor_facade := 0
	for pl in placements:
		var p: Vector3 = pl["pos"]
		if p.y > max_h:
			continue
		var best := INF
		for q in nav:
			best = minf(best, Vector2(p.x, p.z).distance_to(q))
			if best < radius:
				break
		if best < radius:
			near += 1
			if int(pl["level"]) == 0:
				ground_floor_facade += 1
	var length := 0.0
	var step := 1.0
	length = maxf(float(nav.size()) * step * 0.2, 1.0)
	var per_unit := float(near) / length
	return {"score": minf(per_unit / target_per_unit, 1.0), "near_modules": near, "per_unit": per_unit}


## Répartition en profondeur des éléments visibles depuis `hero` : part de modules et de volumes dans chaque plan ; score = entropie normalisée,
## avec plancher (aucun plan sous 10 %). `plane_of` : Callable(Vector2) -> StringName.
static func depth_distribution(points: PackedVector2Array, plane_of: Callable) -> Dictionary:
	var c: Dictionary = {"foreground": 0, "main": 0, "background": 0}
	for p in points:
		var k := String(plane_of.call(p))
		c[k] = int(c.get(k, 0)) + 1
	var total := maxf(float(points.size()), 1.0)
	var m := 1.0
	for k in c:
		m = minf(m, float(c[k]) / total)
	return {"score": norm_entropy(c) * (1.0 if m >= 0.1 else m / 0.1), "counts": c}


## Diversité fonctionnelle : entropie des types de modules posés + présence de chaque échelle (macro/méso/micro) ; mesure ce que la rue « raconte ».
static func functional_diversity(placements: Array) -> Dictionary:
	var by: Dictionary = {}
	for pl in placements:
		var id := String((pl["rule"] as Object).get("id"))
		by[id] = int(by.get(id, 0)) + 1
	return {"score": norm_entropy(by), "types": by.size()}


## Richesse multi-échelle du CONTENU : répartition des éléments entre macro (volumes de bâtiments + modules de grande taille), méso et micro
## (détails). Taille d'un module = racine cubique de length x depth x height de sa règle (micro < 0,5 ; méso < 1,6 ; macro au-delà).
## score = entropie normalisée des trois échelles x pénalité si une échelle pèse moins de 8 % : seulement de grandes formes, ou seulement des détails, est pénalisé.
static func scale_richness(volume_count: int, placements: Array) -> Dictionary:
	var c := {"macro": volume_count, "meso": 0, "micro": 0}
	for pl in placements:
		var r: HD2DPlacementRule = pl["rule"]
		var size := pow(maxf(r.length, 0.05) * maxf(r.depth, 0.05) * maxf(r.height, 0.05), 1.0 / 3.0)
		var k := "micro" if size < 0.5 else ("meso" if size < 1.6 else "macro")
		c[k] = int(c[k]) + 1
	var tot := float(int(c["macro"]) + int(c["meso"]) + int(c["micro"]))
	var m := 1.0
	for k in c:
		m = minf(m, float(c[k]) / maxf(tot, 1.0))
	return {"score": norm_entropy(c) * minf(m / 0.08, 1.0), "counts": c}


## Cohérence sémantique : 1 - violations / placements vérifiés (HD2DPlacer.verify).
static func semantic_coherence(verify: Dictionary) -> float:
	var checked := float(verify["checked"])
	if checked <= 0.0:
		return 1.0
	return 1.0 - float((verify["violations"] as Array).size()) / checked


static func judge(m: Dictionary) -> Dictionary:
	var fails := PackedStringArray()
	for k in THRESHOLDS:
		if not m.has(k):
			continue
		var t: Dictionary = THRESHOLDS[k]
		if t.has("min") and float(m[k]) < float(t["min"]):
			fails.append(k)
		if t.has("max") and float(m[k]) > float(t["max"]):
			fails.append(k)
	return {"ok": fails.is_empty(), "failures": fails}
