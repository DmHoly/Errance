class_name CyberGen
extends RefCounted
## Générateur urbain cyberpunk : grammaire de composition en cinq couches.
##   1. quartiers (HD2DDistrictMap) et champ de détails (HD2DDensityField) ;
##   2. plan des lots : rangées le long des rues, grappes de lots de hauteurs corrélées, rôles de cadrage / point focal (HD2DArtDirector),
##      plafonds de hauteur issus du tube de visibilité ;
##   3. assemblage de volumes par bâtiment (socle, fût, jumeaux, retraits, annexes) ;
##   4. ancres sémantiques émises par chaque volume (façade, devanture, toit, pied de mur…) et par la rue (trottoir, caniveau, place) ;
##   5. règles de placement contextuel (HD2DPlacer) et constructeurs de modules (climatiseurs, balcons, enseignes, mobilier…).
## Tout est déterministe à partir de la graine. Le moteur (addons/hd2d) ne contient rien de spécifique au cyberpunk : ce fichier est le biome.

const FLOOR_H := 1.3
const GROUND_H := 1.9
const ROW_START := [4.9, 14.4, 26.0]
const ROW_DEPTH := [9.0, 11.2, 14.0]
const ROW_HEIGHT := [1.0, 1.35, 1.8]
const FACE_DIRS := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
const SIGN_SMALL := [0, 1, 4, 5]
const SIGN_BIG := [2, 3, 6, 7]
const TUBES := {"turquoise": Color(0.27, 1.0, 0.89), "sodium": Color(1.0, 0.6, 0.16), "acid": Color(0.69, 1.0, 0.27), "red": Color(1.0, 0.27, 0.22), "white": Color(0.84, 0.93, 1.0)}

var city                                  # Node3D du biome (path_x, terrain, constantes de la ville)
var director: HD2DArtDirector
var rng := RandomNumberGenerator.new()
var seed_value := 7
var mass_mode := "district"                # "noise" (itération 6) | "district" | "cluster"
var districts: HD2DDistrictMap
var detail_field: HD2DDensityField
var anchors := HD2DAnchorSet.new()
var buildings: Array[Dictionary] = []
var placements: Array[Dictionary] = []
var rules: Array = []
var bridges: Array[Dictionary] = []
var yards: Array[Dictionary] = []
var cables := 0
var props := HD2DMeshBatch.new()
var root: Node3D
var renderer
var lights_budget := 96
var stats: Dictionary = {}
var verify_result: Dictionary = {"checked": 0, "violations": []}
var _facade_mat: ShaderMaterial
var _neon_cache: Dictionary = {}
var _poster_mats: Array[StandardMaterial3D] = []
var _steam_mat: StandardMaterial3D
var _steam_count := 0


func setup(p_city, p_director: HD2DArtDirector, p_seed: int, p_mass_mode := "district") -> void:
	city = p_city
	director = p_director
	seed_value = p_seed
	mass_mode = p_mass_mode
	rng.seed = p_seed


# ---------------------------------------------------------------- 1. quartiers et champ de détails

func build_districts() -> void:
	districts = HD2DDistrictMap.new(seed_value)
	districts.warp = 5.0
	var px := func(z: float) -> float: return city.path_x(z)
	# rythme le long de la rue : marché à l'entrée, habitat dense, place technique, zone industrielle au fond ; les deux côtés diffèrent
	districts.add(Vector2(px.call(60.0) - 8.0, 60.0), &"market")
	districts.add(Vector2(px.call(58.0) + 12.0, 58.0), &"residential")
	districts.add(Vector2(px.call(46.0) - 12.0, 46.0), &"residential")
	districts.add(Vector2(px.call(46.0) + 12.0, 46.0), &"market")
	districts.add(Vector2(px.call(34.0) - 13.0, 34.0), &"technical")
	districts.add(Vector2(px.call(34.0) + 13.0, 34.0), &"market")
	districts.add(Vector2(px.call(22.0) - 12.0, 22.0), &"industrial")
	districts.add(Vector2(px.call(22.0) + 12.0, 22.0), &"technical")
	districts.add(Vector2(px.call(8.0), 8.0), &"industrial")
	# champ de détails : plus riche près du parcours, des ruelles, des bords de place et des devantures de marché
	detail_field = HD2DDensityField.new(seed_value, 0.08)
	detail_field.base = 0.28
	detail_field.noise_amount = 0.35
	var z := 10.0
	while z < 62.0:
		detail_field.add_blob(city.path_x(z), z, 5.5, 0.22)
		z += 4.0
	for a in city.ALLEYS:
		var az: float = a["z"]
		detail_field.add_blob(city.path_x(az) + float(a["side"]) * 5.0, az, 4.5, 0.6)
	detail_field.add_blob(city.path_x(city.PLAZA_Z), city.PLAZA_Z, 7.0, 0.3)


# ---------------------------------------------------------------- 2. plan des lots

func _lot_floors(dp: Dictionary, cx: float, zc: float, row: int, cl_mul: float, cl_ramp: float, cl_idx: int) -> float:
	var zn := director.zone_at(zc)
	var rnd := rng.randf_range(0.97, 1.03)
	var f_lo: float = (dp["floors"] as Array)[0]
	var f_hi: float = (dp["floors"] as Array)[1]
	var m := director.mass(cx, zc)
	var rk := 0.55 if row == 0 else 1.0                  # première rangée : bâti de front de rue, plus bas que les rangées de fond
	match mass_mode:
		"noise":
			return lerpf(4.0, 12.0, m) * float(zn["height"]) * float(ROW_HEIGHT[row]) * rng.randf_range(0.88, 1.12)
		"district":
			return lerpf(f_lo, f_hi, clampf(0.5 + (m - 0.5) * 0.5 + rng.randf_range(-0.22, 0.22), 0.0, 1.0)) * float(dp["height"]) * float(zn["height"]) * float(ROW_HEIGHT[row]) * rk * rnd
		_:
			return lerpf(f_lo, f_hi, clampf(0.5 + (m - 0.5) * 1.0, 0.0, 1.0)) * float(dp["height"]) * float(zn["height"]) * float(ROW_HEIGHT[row]) * rk * cl_mul * (1.0 + cl_ramp * cl_idx) * rnd


func plan_lots() -> void:
	buildings.clear()
	var depth_z: int = city.D
	var raw: Array[Dictionary] = []
	for side in [-1.0, 1.0]:
		for row in 3:
			var z := 3.0
			var cl_left := 0
			var cl_mul := 1.0
			var cl_ramp := 0.0
			var cl_idx := 0
			var cl_type: StringName = &""
			while z < float(depth_z) - 1.0:
				var gx: float = city.path_x(z + 3.0) + float(side) * (float(ROW_START[row]) + 5.0)
				var dist := districts.at(gx, z + 3.0)
				var dtype: StringName = dist["type"]
				var dp := CyberDistricts.params(dtype)
				var lot_r: Array = dp["lot"]
				var lw := rng.randf_range(float(lot_r[0]), float(lot_r[1]))
				var zc := z + lw * 0.5
				z += lw
				var depth: float = float(ROW_DEPTH[row]) * rng.randf_range(0.9, 1.0)
				var cx: float = city.path_x(zc) + float(side) * (float(ROW_START[row]) + depth * 0.5)
				var center := Vector2(cx, zc)
				var half := Vector2(depth * 0.5, lw * 0.5 - 0.15)
				if cx - half.x < -1.0 or cx + half.x > float(city.W) + 1.0:
					continue
				if cl_left <= 0 or dtype != cl_type:                       # nouvelle grappe : voisins de hauteur apparentée
					cl_left = rng.randi_range(2, 4)
					cl_mul = rng.randf_range(0.88, 1.12)
					cl_ramp = rng.randf_range(-0.04, 0.05)
					cl_idx = 0
					cl_type = dtype
				var dsi := districts.index_at(cx, zc)
				cl_left -= 1
				cl_idx += 1
				if row == 0 and zc > 10.0 and rng.randf() < float(director.zone_at(zc)["gap"]) + float(dp["gap"]) * 0.5 and director.enabled:
					continue
				if city.lot_blocked(center, half, row):
					continue
				var floors := _lot_floors(dp, cx, zc, row, cl_mul, cl_ramp, cl_idx)
				raw.append({"center": center, "half": half, "side": float(side), "row": row, "district": dsi, "type": dtype, "params": dp,
						"floors": floors, "seed": rng.randf_range(0.0, 8.0)})
	# rôles de cadrage / point focal selon la projection caméra
	var rects: Array = []
	for r in raw:
		rects.append(Rect2((r["center"] as Vector2) - (r["half"] as Vector2), (r["half"] as Vector2) * 2.0))
	var refs: Array = []
	for zr in [57.0, 48.0, 38.0, 30.0, 24.0]:
		refs.append(Vector2(city.path_x(zr), zr))
	var roles: Array = director.assign_roles(rects, refs) if director.enabled else []
	for i in raw.size():
		var b := raw[i]
		b["role"] = String(roles[i]) if not roles.is_empty() else "main"
		var floors: float = b["floors"]
		if int(b["row"]) == 0 and (b["center"] as Vector2).y < 17.0:
			floors = maxf(floors, 9.0)                                          # portique du fond : des deux côtés, des tours assez hautes pour porter des passerelles
		if b["role"] == "frame":
			floors = maxf(floors, 11.0)
		elif b["role"] == "focal":
			floors = maxf(floors * 1.25, 10.0)
		var cap := director.clearance(b["center"], b["half"])
		var h := GROUND_H + floors * FLOOR_H
		var shed := false
		var nfl := int(round(floors))
		if h > cap:
			nfl = int(floor((cap - GROUND_H) / FLOOR_H))
			if nfl < 2:
				if int(b["row"]) == 0 and cap >= GROUND_H:
					nfl = 0                                                # volume bas côté caméra (kiosque, atelier, conteneurs)
					shed = true
				else:
					yards.append({"center": b["center"], "half": b["half"], "cap": cap, "side": b["side"], "type": b["type"], "params": b["params"]})
					continue                                               # lot sans bâtiment : cour (conteneurs, caisses), pas de vide total
		b["floors"] = nfl
		b["cap"] = cap
		b["shed"] = shed
		b["id"] = buildings.size()
		var dpp: Dictionary = b["params"]
		var tints: Array = dpp["tints"]
		b["tint"] = (tints[rng.randi() % tints.size()] as Color) * rng.randf_range(0.82, 1.05)
		buildings.append(b)


# ---------------------------------------------------------------- 3. assemblage de volumes

func _pick(arr: Array) -> int:
	return int(arr[rng.randi() % arr.size()])


func _vol(mn: Vector3, mx: Vector3, variant: int, bay: float, kind: String) -> Dictionary:
	return {"min": mn, "max": mx, "variant": variant, "bay": bay, "kind": kind}


func compose(b: Dictionary) -> void:
	var dp: Dictionary = b["params"]
	var c: Vector2 = b["center"]
	var hf: Vector2 = b["half"]
	var side: float = b["side"]
	var floors: int = b["floors"]
	var vols: Array[Dictionary] = []
	var street_is_max := side < 0.0
	var x0 := c.x - hf.x
	var x1 := c.x + hf.x
	var z0 := c.y - hf.y
	var z1 := c.y + hf.y
	var variants: Array = dp["variants"]
	var pal: int = dp["palette"]
	# emprise d'un volume : retraits depuis la rue, le fond et les deux côtés
	var rect := func(ins_street: float, ins_back: float, ins_z0: float, ins_z1: float) -> Array:
		var xs: float = (x1 - ins_street) if street_is_max else (x0 + ins_street)
		var xb: float = (x0 + ins_back) if street_is_max else (x1 - ins_back)
		return [minf(xs, xb), maxf(xs, xb), z0 + ins_z0, z1 - ins_z1]
	if b["shed"]:
		var h: float = clampf(float(b["cap"]), GROUND_H, GROUND_H + 0.6)
		vols.append(_vol(Vector3(x0, -0.2, z0), Vector3(x1, h, z1), _pick([0, 3]), rng.randf_range(1.2, 2.0), "shed"))
	elif floors <= 3:
		vols.append(_vol(Vector3(x0, -0.2, z0), Vector3(x1, GROUND_H + floors * FLOOR_H, z1), _pick(dp["podium"]), rng.randf_range(1.2, 2.2), "base"))
	else:
		var pf: int = rng.randi_range(int((dp["podium_floors"] as Array)[0]), int((dp["podium_floors"] as Array)[1]))
		var ph := GROUND_H + pf * FLOOR_H
		vols.append(_vol(Vector3(x0, -0.2, z0), Vector3(x1, ph, z1), _pick(dp["podium"]), rng.randf_range(1.3, 2.2), "podium"))
		var ins_street := 0.0 if rng.randf() < 0.6 else rng.randf_range(0.5, 1.1)
		var ins_back := rng.randf_range(0.0, hf.x * 0.5)
		var ins_a := rng.randf_range(0.0, minf(1.6, hf.y * 0.3))
		var ins_b := rng.randf_range(0.0, minf(1.6, hf.y * 0.3))
		var top_y := GROUND_H + floors * FLOOR_H
		var bay := rng.randf_range(1.1, 2.1)
		var shaft_var := _pick(variants)
		if hf.y * 2.0 > 7.0 and floors >= 7 and rng.randf() < float(dp["twin"]) and director.enabled:
			var gap := rng.randf_range(0.8, 1.6)
			var zmid := (z0 + z1) * 0.5
			var ra: Array = rect.call(ins_street, ins_back, ins_a, 0.0)
			var rb: Array = rect.call(ins_street, ins_back, 0.0, ins_b)
			var fb := maxi(3, int(round(floors * rng.randf_range(0.55, 0.85))))
			vols.append(_vol(Vector3(ra[0], ph, ra[2]), Vector3(ra[1], top_y, zmid - gap * 0.5), shaft_var, bay, "shaft"))
			vols.append(_vol(Vector3(rb[0], ph, zmid + gap * 0.5), Vector3(rb[1], GROUND_H + fb * FLOOR_H, rb[3]), _pick(variants), bay * 1.1, "shaft"))
		else:
			var rs: Array = rect.call(ins_street, ins_back, ins_a, ins_b)
			vols.append(_vol(Vector3(rs[0], ph, rs[2]), Vector3(rs[1], top_y, rs[3]), shaft_var, bay, "shaft"))
			if floors >= 8 and rng.randf() < float(dp["setback"]):                  # retrait asymétrique : le gradin recule côté rue
				var th := FLOOR_H * rng.randi_range(2, 4)
				var rt: Array = rect.call(ins_street + rng.randf_range(0.7, 1.5), ins_back + rng.randf_range(0.0, 0.8), ins_a + rng.randf_range(0.0, 0.8), ins_b + rng.randf_range(0.2, 1.4))
				if rt[1] - rt[0] > 1.6 and rt[3] - rt[2] > 1.6:
					vols.append(_vol(Vector3(rt[0], top_y, rt[2]), Vector3(rt[1], top_y + th, rt[3]), _pick(variants), bay * 0.9, "tier"))
					if floors >= 12 and rng.randf() < 0.4:
						var rt2: Array = rect.call(ins_street + 1.8, ins_back + 1.2, ins_a + 1.2, ins_b + 1.6)
						if rt2[1] - rt2[0] > 1.2 and rt2[3] - rt2[2] > 1.2:
							vols.append(_vol(Vector3(rt2[0], top_y + th, rt2[2]), Vector3(rt2[1], top_y + th + FLOOR_H * 2.0, rt2[3]), _pick(variants), bay * 0.8, "tier"))
		# annexe en saillie sur le trottoir (devanture, kiosque) : un étage, côté rue
		if rng.randf() < float(dp["annex"]) and (not director.enabled or float(b["cap"]) > GROUND_H + 1.0 or b["cap"] == INF):
			var ext := rng.randf_range(0.5, 1.0)
			var len := rng.randf_range(2.0, minf(4.2, hf.y * 2.0 - 0.6))
			var zc2 := rng.randf_range(z0 + len * 0.5 + 0.2, z1 - len * 0.5 - 0.2)
			var xs: float = x1 if street_is_max else x0
			var ax0: float = xs - 0.3 if street_is_max else xs - ext
			var ax1: float = xs + ext if street_is_max else xs + 0.3
			vols.append(_vol(Vector3(ax0, -0.2, zc2 - len * 0.5), Vector3(ax1, GROUND_H + 0.15, zc2 + len * 0.5), _pick([0, 3, 5]), rng.randf_range(1.0, 1.6), "annex"))
	var top := 0.0
	for v in vols:
		(v as Dictionary)["pal"] = pal
		top = maxf(top, (v["max"] as Vector3).y)
	b["volumes"] = vols
	b["top"] = top
	b["height"] = top
	b["room"] = (float(b["cap"]) - top) if float(b["cap"]) != INF else 99.0


# ---------------------------------------------------------------- 4. ancres sémantiques

func _feature_at(x: float, z: float) -> String:
	if city.plaza_e(x, z) < 1.3:
		return "plaza"
	for a in city.ALLEYS:
		if (x - city.path_x(z)) * float(a["side"]) > 0.0 and absf(z - float(a["z"])) < float(city.ALLEY_HALF) + 1.0:
			return "alley"
	return ""


func _anchor(kind: StringName, pos: Vector3, n: Vector3, host: int, tags: PackedStringArray, length: float, depth: float, height: float, level := 0) -> HD2DAnchor:
	var a := HD2DAnchor.new(kind, pos, n, host)
	a.tags = tags
	a.free_length = length
	a.free_depth = depth
	a.free_height = height
	a.level = level
	anchors.add(a)
	return a


func emit_anchors(b: Dictionary) -> void:
	var id: int = b["id"]
	var side: float = b["side"]
	var cam3 := Vector3(director.toward_camera().x, 0.0, director.toward_camera().y)
	var vols: Array = b["volumes"]
	for vi in vols.size():
		var v: Dictionary = vols[vi]
		var mn: Vector3 = v["min"]
		var mx: Vector3 = v["max"]
		var bay: float = v["bay"]
		var grounded := mn.y < 0.3
		for n in FACE_DIRS:
			var size := mx - mn
			var length := size.z if absf(n.x) > 0.5 else size.x
			var cxf: float = (mx.x if n.x > 0.0 else mn.x) if absf(n.x) > 0.5 else (mn.x + mx.x) * 0.5
			var czf: float = (mx.z if n.z > 0.0 else mn.z) if absf(n.z) > 0.5 else (mn.z + mx.z) * 0.5
			var tangent := Vector3.UP.cross(n).normalized()
			var start_xz := Vector3(cxf, 0.0, czf) - tangent * (length * 0.5)
			var out_pt: Vector3 = Vector3(cxf, 0.0, czf) + n * 1.2
			var tags := PackedStringArray()
			var street: bool = n.x * (-side) > 0.5
			if street:
				tags.append("street")
			if n.dot(cam3) > 0.3:
				tags.append("camera_side")
			var feat := _feature_at(out_pt.x, out_pt.z)
			if feat != "":
				tags.append(feat)
			if tags.is_empty() and rng.randf() > 0.12:
				continue                                                  # faces cachées : presque aucun détail
			var base_y := maxf(mn.y, 0.0)
			var ground_h: float = city.terrain.height_at(cxf, czf)
			if grounded:
				# bande d'enseignes, devantures, pied de mur, lames, tuyaux, escaliers
				var band := _anchor(&"sign_band", start_xz + tangent * 0.25 + Vector3(0, ground_h + GROUND_H + 0.35, 0) + n * 0.03, n, id, tags, maxf(length - 0.5, 0.1), 1.0, 1.2)
				band.tangent = tangent
				var slots := int(floor(length / bay))
				for s in slots:
					var a := _anchor(&"ground_front", start_xz + tangent * (s * bay + 0.1) + Vector3(0, ground_h, 0) + n * 0.02, n, id, tags, bay - 0.2, 1.6, GROUND_H)
					a.tangent = tangent
					var w := _anchor(&"wall_base", start_xz + tangent * (s * bay + 0.1) + Vector3(0, ground_h, 0) + n * 0.02, n, id, tags, bay - 0.2, 1.0, 2.6)
					w.tangent = tangent
					var aw := _anchor(&"awning_site", start_xz + tangent * (s * bay + 0.1) + Vector3(0, ground_h, 0) + n * 0.02, n, id, tags, bay - 0.2, 1.2, 2.6)
					aw.tangent = tangent
				var ns := int(floor(length / 4.5))
				for s in ns:
					var bl := _anchor(&"blade_site", start_xz + tangent * (s * 4.5 + 1.6) + Vector3(0, ground_h + rng.randf_range(3.2, 5.0), 0) + n * 0.02, n, id, tags, 0.5, 1.2, 2.4)
					bl.tangent = tangent
				if length > 2.2 and (street or tags.size() > 0):
					var pp := _anchor(&"pipe_line", start_xz + tangent * rng.randf_range(0.6, length - 0.6) + Vector3(0, ground_h, 0) + n * 0.02, n, id, tags, 0.3, 0.3, mx.y)
					pp.tangent = tangent
					var st := _anchor(&"stair_site", start_xz + tangent * rng.randf_range(0.3, maxf(length - 1.9, 0.4)) + Vector3(0, ground_h, 0) + n * 0.02, n, id, tags, 1.7, 1.0, mx.y)
					st.tangent = tangent
			# façade : par étage et par travée, sous-échantillonnée (au plus ~26 ancres par face)
			var l0: int = maxi(1, int(ceil((mn.y - GROUND_H) / FLOOR_H)))
			var l1: int = int(floor((mx.y - GROUND_H) / FLOOR_H)) - 1
			if l1 >= l0 and length > 1.8:
				var nslots := int(floor(length / 1.8))
				var total := (l1 - l0 + 1) * nslots
				var keep := 26.0 / maxf(total, 1.0)
				for lv in range(l0, l1 + 1):
					for s in nslots:
						if keep < 1.0 and rng.randf() > keep:
							continue
						var fa := _anchor(&"facade", start_xz + tangent * (s * 1.8 + 0.1) + Vector3(0, ground_h + GROUND_H + lv * FLOOR_H + 0.35, 0) + n * 0.02, n, id, tags, 1.6, 1.2, 1.0, lv)
						fa.tangent = tangent
			# bord de toit : enseignes sur toit, antennes
			var is_top: bool = vi == vols.size() - 1 or (v["kind"] != "podium" and v["kind"] != "annex" and v["kind"] != "base" and mx.y >= float(b["top"]) - 0.01)
			if is_top and (street or n.dot(cam3) > 0.3) and length > 3.0 and mx.y > GROUND_H + 3.0:
				var re := _anchor(&"roof_edge", start_xz + tangent * 0.6 + Vector3(0, ground_h + mx.y, 0) + n * 0.1, n, id, tags, length - 1.2, 1.2, float(b["room"]))
				re.tangent = tangent
		# toit : points libres
		var covered := false
		for ov in vols:
			if ov != v and (ov["min"] as Vector3).y >= mx.y - 0.01 and (ov["min"] as Vector3).x < mx.x and (ov["max"] as Vector3).x > mn.x and (ov["min"] as Vector3).z < mx.z and (ov["max"] as Vector3).z > mn.z:
				covered = true
		if not covered and mx.x - mn.x > 1.8 and mx.z - mn.z > 1.8 and v["kind"] != "annex":
			var nroof := 2 + int((mx.x - mn.x) * (mx.z - mn.z) / 7.0)
			var gh: float = city.terrain.height_at((mn.x + mx.x) * 0.5, (mn.z + mx.z) * 0.5)
			for k in mini(nroof, 9):
				var rp := Vector3(rng.randf_range(mn.x + 0.9, mx.x - 0.9), gh + mx.y, rng.randf_range(mn.z + 0.9, mx.z - 0.9))
				var ra := _anchor(&"roof", rp, Vector3.UP, id, PackedStringArray(), minf(mx.x - mn.x - 1.0, 2.6), minf(mx.z - mn.z - 1.0, 2.6), float(b["room"]) if float(b["room"]) < 90.0 else 6.0)
				ra.tangent = Vector3.RIGHT


## Sites de cadrage : positions de premier plan sur les bords de l'écran pour plusieurs positions du personnage (voir HD2DArtDirector.screen_coords).
## Chaque site est ramené au trottoir le plus proche ; la règle frame_pole y pose un poteau de réseau, masse verticale fine qui cadre sans masquer.
func emit_framing_anchors() -> void:
	var dir := director.toward_camera()
	var perp := Vector2(dir.y, -dir.x)
	var dh := director.horizontal_distance()
	var zr := 16.0
	while zr < 60.0:
		var hero := Vector2(city.path_x(zr), zr)
		for sgn in [-1.0, 1.0]:
			var t := 0.3 + 0.13 * float((int(zr) / 3 + (0 if sgn < 0.0 else 1)) % 3)          # trois profondeurs de premier plan en alternance
			var vis: float = tan(deg_to_rad(director.fov_deg * 0.5)) * director.aspect * director.distance * (1.0 - t)
			var rel: Vector2 = dir * (t * dh) + perp * (float(sgn) * vis * 0.72)
			var tgt := hero + rel
			if tgt.y < 6.0 or tgt.y > 66.0:
				continue
			var side := signf(tgt.x - float(city.path_x(tgt.y)))
			var sx: float = float(city.path_x(tgt.y)) + side * (float(city.STREET_HALF) + 0.75)
			if absf(sx - tgt.x) > 5.0 or _feature_at(sx, tgt.y) != "":
				continue
			var a := _anchor(&"frame_site", Vector3(sx, city.terrain.height_at(sx, tgt.y), tgt.y), Vector3(-side, 0, 0), -1, PackedStringArray(["street", "frame"]), 0.6, 0.6, minf(9.0, director.clearance(Vector2(sx, tgt.y), Vector2(0.4, 0.4))))
			a.tangent = Vector3(0, 0, 1)
		zr += 3.0


func emit_street_anchors() -> void:
	var z := 8.0
	while z < 64.0:
		var px: float = city.path_x(z)
		for s in [-1.0, 1.0]:
			var x: float = px + float(s) * (float(city.STREET_HALF) + 0.55)
			var tags := PackedStringArray(["street"])
			var feat := _feature_at(x, z)
			if feat != "":
				tags = PackedStringArray([feat])
			var gh: float = city.terrain.height_at(x, z)
			var a := _anchor(&"sidewalk", Vector3(x, gh, z), Vector3(-float(s), 0, 0), -1, tags, 1.6, 1.0, 4.0)
			a.tangent = Vector3(0, 0, 1)
			# caniveau : au bord de la chaussée, côté bordure
			if fmod(z, 7.0) < 2.2:
				var dx: float = px + float(s) * (float(city.STREET_HALF) - 0.3)
				var d := _anchor(&"drain", Vector3(dx, city.terrain.height_at(dx, z), z), Vector3.UP, -1, PackedStringArray(["street"]), 0.8, 0.8, 0.4)
				d.tangent = Vector3(0, 0, 1)
		z += 2.2
	# creux de la place : grilles d'évacuation
	var pc := Vector2(city.path_x(city.PLAZA_Z), city.PLAZA_Z)
	for k in 4:
		var ang := k * TAU / 4.0 + 0.7
		var q := pc + Vector2(cos(ang) * 3.2, sin(ang) * 2.4)
		var dd := _anchor(&"drain", Vector3(q.x, city.terrain.height_at(q.x, q.y), q.y), Vector3.UP, -1, PackedStringArray(["plaza"]), 0.8, 0.8, 0.4)
		dd.tangent = Vector3(1, 0, 0)
	var cdir := director.toward_camera()
	var cpos := pc - cdir * 4.5                                          # le point focal de la place est derrière le personnage (plan d'arrière-plan)
	var cen := _anchor(&"plaza_center", Vector3(cpos.x, city.terrain.height_at(cpos.x, cpos.y), cpos.y), Vector3.UP, -1, PackedStringArray(["plaza"]), 3.0, 3.0, 6.0)
	cen.tangent = Vector3.RIGHT
	for k in 6:                                                           # bords de place : mobilier
		var ang2 := k * TAU / 6.0 + 0.4
		var q2 := pc + Vector2(cos(ang2) * city.PLAZA_R.x * 0.78, sin(ang2) * city.PLAZA_R.y * 0.78)
		var etags := PackedStringArray(["plaza"])
		if Vector2(cos(ang2), sin(ang2)).dot(cdir) > 0.2:
			etags.append("camera_side")                                   # entre la caméra et le personnage : pas de volume haut
		var pe := _anchor(&"plaza_edge", Vector3(q2.x, city.terrain.height_at(q2.x, q2.y), q2.y), Vector3(-cos(ang2), 0, -sin(ang2)), -1, etags, 2.6, 1.2, 3.0)
		pe.tangent = Vector3(-sin(ang2), 0, cos(ang2))


# ---------------------------------------------------------------- 5. règles de placement

func _dens(key: String, mul := 1.0, alley_boost := 0.0) -> Callable:
	return func(ctx: Dictionary) -> float:
		var w: Dictionary = ctx.get("w", {})
		var base := float(w.get(key, 0.5))
		return clampf(base * float(ctx["field"]) * float(ctx["vis"]) * mul + (alley_boost if ctx["alley"] else 0.0), 0.0, 1.0)


func make_rules() -> void:
	rules.clear()
	var R := func(id: StringName, kinds: Array, props_: Dictionary) -> void:
		rules.append(HD2DPlacementRule.make(id, kinds, props_))
	R.call(&"door", [&"ground_front"], {"length": 0.9, "depth": 0.3, "height": 1.8, "max_per_host": 2, "density": _dens("door", 0.8), "priority": 0})
	R.call(&"shopfront", [&"ground_front"], {"length": 0.9, "depth": 0.3, "height": 1.6, "fill": true, "conflicts": [&"door"], "density": _dens("shopfront", 1.2), "priority": 1})
	R.call(&"stall", [&"wall_base"], {"length": 2.0, "depth": 0.9, "height": 2.2, "need_tags": ["street"], "min_spacing": 5.0, "conflicts": [], "density": _dens("stall", 0.9), "priority": 2})
	R.call(&"awning", [&"awning_site"], {"length": 0.9, "depth": 1.0, "height": 2.4, "fill": true, "requires": [&"shopfront"], "density": _dens("awning", 0.9), "priority": 3})
	R.call(&"poster", [&"wall_base"], {"length": 0.9, "depth": 0.05, "height": 1.7, "conflicts": [&"stall", &"trash_pile", &"dumpster", &"vending"], "density": _dens("poster", 0.8), "priority": 4})
	R.call(&"shop_sign", [&"sign_band"], {"length": 2.6, "depth": 0.1, "height": 1.2, "requires": [&"shopfront"], "min_spacing": 3.2, "density": _dens("signband", 1.1), "priority": 5})
	R.call(&"shop_sign_big", [&"sign_band"], {"length": 3.6, "depth": 0.1, "height": 1.2, "requires": [&"shopfront"], "min_spacing": 6.0, "density": _dens("signband", 0.7), "priority": 5})
	R.call(&"blade_sign", [&"blade_site"], {"length": 0.5, "depth": 1.1, "height": 2.4, "min_spacing": 6.0, "density": _dens("blade", 0.9), "priority": 6})
	R.call(&"pipe_run", [&"pipe_line"], {"length": 0.3, "depth": 0.3, "max_per_host": 2, "density": _dens("pipe", 1.3), "priority": 7})
	R.call(&"stairs", [&"stair_site"], {"length": 1.6, "depth": 1.0, "max_per_host": 1, "conflicts": [&"pipe_run"], "density": _dens("stairs", 1.0), "priority": 8})
	R.call(&"balcony", [&"facade"], {"length": 1.5, "depth": 0.7, "height": 1.0, "min_level": 2, "conflicts": [&"ac_unit"], "min_spacing": 2.2, "density": _dens("balcony", 0.55), "priority": 9})
	R.call(&"ac_unit", [&"facade"], {"length": 0.9, "depth": 0.45, "height": 0.6, "min_level": 1, "min_spacing": 1.8, "conflicts": [&"balcony"], "density": _dens("ac", 0.35), "priority": 10})
	R.call(&"duct", [&"facade"], {"length": 1.7, "depth": 0.35, "height": 0.4, "min_level": 1, "min_spacing": 3.0, "conflicts": [&"balcony", &"ac_unit"], "density": _dens("duct", 0.25), "priority": 11})
	R.call(&"vent_stack", [&"roof"], {"length": 0.8, "depth": 0.8, "height": 1.8, "max_per_host": 2, "density": _dens("vent", 0.9), "priority": 12})
	R.call(&"roof_tank", [&"roof"], {"length": 1.8, "depth": 1.8, "height": 2.2, "max_per_host": 1, "density": _dens("tank", 0.9), "priority": 13})
	R.call(&"roof_ac", [&"roof"], {"length": 2.0, "depth": 1.0, "height": 0.8, "max_per_host": 2, "density": _dens("roof_ac", 0.9), "priority": 14})
	R.call(&"roof_clutter", [&"roof"], {"length": 1.4, "depth": 1.2, "height": 0.5, "max_per_host": 5, "min_spacing": 1.6, "density": func(c: Dictionary) -> float: return clampf(0.55 * float(c["field"]) * 2.0 + 0.2, 0.0, 0.9), "priority": 13})
	R.call(&"antenna", [&"roof"], {"length": 0.6, "depth": 0.6, "height": 4.2, "max_per_host": 1, "density": _dens("antenna", 0.9), "priority": 15})
	R.call(&"billboard", [&"roof_edge"], {"length": 3.4, "depth": 0.5, "height": 2.6, "max_per_host": 1, "min_spacing": 12.0, "density": _dens("billboard", 1.0), "priority": 16})
	R.call(&"trash_pile", [&"wall_base"], {"length": 1.2, "depth": 0.8, "height": 0.6, "conflicts": [&"stall", &"vending"], "density": _dens("trash", 0.55, 0.12), "priority": 17})
	R.call(&"dumpster", [&"wall_base"], {"length": 1.3, "depth": 0.7, "height": 0.9, "conflicts": [&"stall", &"vending", &"trash_pile"], "min_spacing": 5.0, "density": _dens("trash", 0.28, 0.18), "priority": 18})
	R.call(&"vending", [&"wall_base"], {"length": 0.8, "depth": 0.6, "height": 1.3, "need_tags": ["street"], "conflicts": [&"stall", &"trash_pile", &"dumpster"], "min_spacing": 9.0, "density": _dens("vending", 0.75), "priority": 19})
	R.call(&"crates", [&"wall_base"], {"length": 1.0, "depth": 0.8, "height": 0.9, "conflicts": [&"stall", &"vending", &"dumpster"], "density": _dens("trash", 0.3, 0.1), "priority": 20})
	R.call(&"steam_vent", [&"wall_base"], {"length": 0.8, "depth": 0.8, "height": 1.0, "min_spacing": 10.0, "need_tags": ["alley"], "density": _dens("vent", 0.8), "priority": 21})
	R.call(&"frame_pole", [&"frame_site"], {"length": 0.5, "depth": 0.5, "height": 8.0, "min_spacing": 7.0, "density": func(_c: Dictionary) -> float: return 0.9, "priority": 28})
	R.call(&"frame_prop", [&"frame_site"], {"length": 0.5, "depth": 0.5, "height": 1.0, "conflicts": [&"frame_pole"], "min_spacing": 2.5, "density": func(_c: Dictionary) -> float: return 0.9, "priority": 29})
	R.call(&"lamp", [&"sidewalk"], {"length": 0.6, "depth": 0.5, "height": 3.2, "need_tags": ["street"], "min_spacing": 6.4, "density": func(_c: Dictionary) -> float: return 1.0, "priority": 30})
	R.call(&"bollard", [&"sidewalk"], {"length": 0.4, "depth": 0.4, "height": 0.8, "forbid_tags": ["street"], "min_spacing": 3.0, "density": func(_c: Dictionary) -> float: return 0.7, "priority": 31})
	R.call(&"plaza_core", [&"plaza_center"], {"length": 2.8, "depth": 2.8, "height": 5.0, "max_per_host": 1, "density": func(_c: Dictionary) -> float: return 1.0, "priority": 29})
	R.call(&"plaza_stall", [&"plaza_edge"], {"forbid_tags": ["camera_side"], "length": 2.0, "depth": 0.9, "height": 2.4, "min_spacing": 3.5, "density": func(_c: Dictionary) -> float: return 0.7, "priority": 31})
	R.call(&"bench", [&"plaza_edge"], {"length": 1.2, "depth": 0.6, "height": 0.8, "min_spacing": 3.0, "density": func(_c: Dictionary) -> float: return 0.9, "priority": 32})
	R.call(&"drain_grate", [&"drain"], {"length": 0.7, "depth": 0.7, "height": 0.2, "density": func(_c: Dictionary) -> float: return 1.0, "priority": 33})


func _context(a: HD2DAnchor, _r: HD2DPlacementRule) -> Dictionary:
	var w: Dictionary = {}
	if a.host >= 0:
		w = (buildings[a.host]["params"] as Dictionary)["w"]
	var vis := 1.0 if (a.has_tag(&"camera_side") or a.has_tag(&"street")) else 0.3
	return {"w": w, "field": detail_field.value(a.pos.x, a.pos.z), "vis": vis, "alley": a.has_tag(&"alley")}


func place_all() -> void:
	make_rules()
	placements = HD2DPlacer.run(rules, anchors, rng, _context)
	stats["placements"] = placements.size()
	var by: Dictionary = {}
	for pl in placements:
		var id := String((pl["rule"] as HD2DPlacementRule).id)
		by[id] = int(by.get(id, 0)) + 1
	stats["by_rule"] = by
	var ver := HD2DPlacer.verify(placements)
	verify_result = ver
	stats["semantic_checked"] = ver["checked"]
	stats["semantic_violations"] = (ver["violations"] as Array).size()
	stats["semantic_examples"] = (ver["violations"] as Array).slice(0, 5)


# ---------------------------------------------------------------- 6. instanciation

func facade_material() -> ShaderMaterial:
	if _facade_mat == null:
		_facade_mat = ShaderMaterial.new()
		_facade_mat.shader = load("res://addons/hd2d/shaders/facade.gdshader")
		_facade_mat.set_shader_parameter("wall_tex", HD2DMaterials.load_texture("res://assets/textures/concrete/albedo.png", true))
		_facade_mat.set_shader_parameter("wall_nrm", HD2DMaterials.load_texture("res://assets/textures/concrete/normal.png", true))
		_facade_mat.set_shader_parameter("metal_tex", HD2DMaterials.load_texture("res://assets/textures/metal_plate/albedo.png", true))
		_facade_mat.set_shader_parameter("wall_scale", 1.0 / HD2DMaterials.world_size("concrete"))
	return _facade_mat


func _cu(seed_: float, top_y: float, code: float, bay := 1.4) -> Color:
	return Color(seed_, top_y, code, bay)


## Repère local d'un placement : p = position sur la face, n = normale sortante, t = tangente, b = base (x = t, y = haut, z = n).
func _frame(pl: Dictionary) -> Dictionary:
	var a: HD2DAnchor = pl["anchor"]
	var n := a.normal
	var t := a.tangent
	if absf(n.y) > 0.5:
		return {"p": pl["pos"], "n": Vector3.UP, "t": Vector3.RIGHT, "b": Basis.IDENTITY}
	return {"p": pl["pos"], "n": n, "t": t, "b": Basis(t, Vector3.UP, n)}


func _bx(batch: HD2DMeshBatch, fr: Dictionary, along: float, up: float, out: float, size: Vector3, col: Color, variant: int, seed_: float, extra := Basis.IDENTITY) -> void:
	var center: Vector3 = (fr["p"] as Vector3) + (fr["t"] as Vector3) * along + Vector3.UP * up + (fr["n"] as Vector3) * out
	batch.add_box(center, size, col, _cu(seed_, 999.0, float(variant)), (fr["b"] as Basis) * extra)


func _light(pos: Vector3, col: Color, energy: float, rng_: float, fog := 0.8, essential := false) -> void:
	if lights_budget <= (0 if essential else 30):                 # une réserve est gardée aux lampadaires
		return
	lights_budget -= 1
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_
	l.light_energy = energy
	l.light_volumetric_fog_energy = fog
	l.shadow_enabled = false
	l.position = pos
	root.add_child(l)
	if renderer:
		renderer.register_local_light(l, energy)


func _neon(name: String) -> Dictionary:
	if _neon_cache.has(name):
		return _neon_cache[name]
	var tex := HD2DMaterials.load_texture("res://assets/sprites/signs/%s.png" % name, false)
	var img := tex.get_image()
	var best := Color.WHITE
	var bl := -1.0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var l := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
			if l > bl:
				bl = l
				best = c
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/neon_sign.gdshader")
	mat.set_shader_parameter("sign_tex", tex)
	var e := {"mat": mat, "color": best, "size": Vector2(img.get_width(), img.get_height()) / 32.0}
	_neon_cache[name] = e
	return e


## Pose un sprite néon dans un repère donné. scale entier (pixels agrandis ×scale).
func _sign_quad(name: String, p: Vector3, basis: Basis, scale: float, flicker: float, light := true) -> void:
	var e := _neon(name)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = (e["size"] as Vector2) * scale
	mi.mesh = q
	var m := (e["mat"] as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter("flicker", flicker)
	m.set_shader_parameter("phase", rng.randf() * 100.0)
	mi.material_override = m
	mi.transform = Transform3D(basis, p)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	if light:
		_light(p + basis.z * 0.8, e["color"], 1.5, 3.2 * scale * 0.6 + 1.2)


func _poster_quad(p: Vector3, basis: Basis, idx: int) -> void:
	if _poster_mats.is_empty():
		for i in 8:
			var m := StandardMaterial3D.new()
			m.albedo_texture = HD2DMaterials.load_texture("res://assets/sprites/urban/poster_%d.png" % i, false)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			m.roughness = 0.9
			_poster_mats.append(m)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(16, 24) / 32.0 * 2.0
	mi.mesh = q
	mi.material_override = _poster_mats[idx % 8]
	mi.transform = Transform3D(basis, p)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


func _steam(pos: Vector3) -> void:
	if _steam_count >= 12:
		return
	_steam_count += 1
	if _steam_mat == null:
		_steam_mat = StandardMaterial3D.new()
		_steam_mat.albedo_texture = HD2DMaterials.load_texture("res://assets/sprites/urban/steam_sheet.png", false)
		_steam_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		_steam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_steam_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_steam_mat.billboard_keep_scale = true
		_steam_mat.vertex_color_use_as_albedo = true
		_steam_mat.particles_anim_h_frames = 4
		_steam_mat.particles_anim_v_frames = 1
		_steam_mat.particles_anim_loop = false
		_steam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL          # la vapeur reçoit la lumière locale (sodium, néons)
		_steam_mat.roughness = 1.0
		_steam_mat.disable_receive_shadows = true
	var p := GPUParticles3D.new()
	p.amount = 14
	p.lifetime = 3.6
	p.preprocess = 3.6
	p.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 8, 6))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.1
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 16.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3(0.12, 0.08, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.7
	pm.turbulence_noise_scale = 1.6
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	var sc := Curve.new()                                                          # la bouffée grossit en se dissipant
	sc.add_point(Vector2(0, 0.35))
	sc.add_point(Vector2(1, 1.7))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 0.99
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.18, Color(1, 1, 1, 0.85))
	ramp.add_point(0.6, Color(1, 1, 1, 0.45))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	q.material = _steam_mat
	p.draw_pass_1 = q
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(p)
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fv.size = Vector3(2.6, 3.4, 2.6)
	var fm := FogMaterial.new()
	fm.density = 0.22
	fm.albedo = Color("d8cfc0")
	fm.emission = Color(0.08, 0.075, 0.07)
	fv.material = fm
	fv.position = pos + Vector3(0, 1.2, 0)
	root.add_child(fv)


## Teinte des lampadaires selon le quartier : contraste chromatique entre quartiers (sodium, turquoise, blanc chaud).
func _lamp_color(p: Vector3) -> Color:
	var t: StringName = districts.at(p.x, p.z)["type"]
	match String(t):
		"technical":
			return Color(0.3, 0.92, 0.85)
		"residential":
			return Color(1.0, 0.8, 0.5)
		"market":
			return Color(1.0, 0.6, 0.18) if int(p.z) % 3 != 0 else Color(0.7, 1.0, 0.3)
	return Color(1.0, 0.56, 0.16)


# ---------------------------------------------------------------- modules (constructeurs)

func build_module(pl: Dictionary, batch: HD2DMeshBatch, b: Dictionary) -> void:
	var r: HD2DPlacementRule = pl["rule"]
	var fr := _frame(pl)
	var seed_: float = b["seed"] if not b.is_empty() else 0.0
	var dp: Dictionary = b["params"] if not b.is_empty() else {}
	var accent: Color = dp.get("accent", Color(1, 0.6, 0.2))
	var metal := Color(0.62, 0.64, 0.62)
	var dark := Color(0.35, 0.37, 0.38)
	var slot: float = pl.get("slot", 1.0)
	match String(r.id):
		"ac_unit":
			_bx(batch, fr, 0.0, 0.3, 0.23, Vector3(0.9, 0.55, 0.45), metal, 10, seed_)
			_bx(batch, fr, 0.0, 0.3, 0.46, Vector3(0.58, 0.4, 0.03), dark, 12, seed_)
			_bx(batch, fr, -0.3, -0.12, 0.08, Vector3(0.05, 0.5, 0.05), dark, 12, seed_)
		"balcony":
			_bx(batch, fr, 0.0, -0.02, 0.36, Vector3(1.5, 0.07, 0.72), Color(0.5, 0.5, 0.5), 10, seed_)
			_bx(batch, fr, 0.0, 0.62, 0.7, Vector3(1.5, 0.045, 0.045), dark, 12, seed_)
			_bx(batch, fr, -0.73, 0.33, 0.36, Vector3(0.04, 0.58, 0.04), dark, 12, seed_)
			_bx(batch, fr, 0.73, 0.33, 0.36, Vector3(0.04, 0.58, 0.04), dark, 12, seed_)
			_bx(batch, fr, 0.0, 0.33, 0.7, Vector3(1.46, 0.025, 0.025), dark, 12, seed_)
			if rng.randf() < 0.5:                                                # objets de balcon : cuve, bac
				_bx(batch, fr, rng.randf_range(-0.4, 0.4), 0.22, 0.45, Vector3(0.35, 0.36, 0.3), Color(0.5, 0.42, 0.3), 10, seed_)
		"duct":
			_bx(batch, fr, 0.0, 0.2, 0.18, Vector3(1.7, 0.35, 0.35), Color(0.4, 0.42, 0.43), 12, seed_)
			_bx(batch, fr, -0.5, 0.2, 0.18, Vector3(0.06, 0.42, 0.42), dark, 12, seed_)
			_bx(batch, fr, 0.5, 0.2, 0.18, Vector3(0.06, 0.42, 0.42), dark, 12, seed_)
		"pipe_run":
			var h: float = float((pl["anchor"] as HD2DAnchor).free_height) * rng.randf_range(0.55, 1.0)
			var rad := rng.randf_range(0.07, 0.13)
			var center: Vector3 = (fr["p"] as Vector3) + (fr["n"] as Vector3) * (rad + 0.04) + Vector3.UP * (h * 0.5)
			batch.add_cylinder(center, rad, rad, h, Color(0.4, 0.42, 0.42), _cu(seed_, 999.0, 12.0), 8)
			var yy := 0.9
			while yy < h:
				_bx(batch, fr, 0.0, yy, rad + 0.04, Vector3(rad * 2.6, 0.07, rad * 2.6), dark, 12, seed_)
				yy += 1.9
			_bx(batch, fr, 0.0, h, rad * 0.5 + 0.02, Vector3(rad * 2.2, rad * 2.2, rad * 3.0), dark, 12, seed_)
		"stairs":
			var fl: int = rng.randi_range(3, 5)
			for k in fl:
				_bx(batch, fr, 0.0, k * FLOOR_H, 0.5, Vector3(1.6, 0.06, 1.0), Color(0.4, 0.42, 0.42), 12, seed_)
				_bx(batch, fr, 0.0, k * FLOOR_H + 0.5, 0.97, Vector3(1.6, 0.04, 0.04), dark, 12, seed_)
				var dirx := 1.0 if k % 2 == 0 else -1.0
				var ang := atan2(FLOOR_H, 1.3) * dirx
				_bx(batch, fr, 0.0, k * FLOOR_H + FLOOR_H * 0.5, 0.5, Vector3(1.75, 0.05, 0.08), dark, 12, seed_, Basis(Vector3(0, 0, 1), ang))
		"awning":
			var cols := [Color(0.5, 0.14, 0.1), Color(0.12, 0.34, 0.34), Color(0.22, 0.24, 0.26), Color(0.42, 0.36, 0.12)]
			var ac: Color = cols[int(seed_ * 5.0) % 4]
			_bx(batch, fr, 0.0, 2.3, 0.55, Vector3(slot, 0.06, 1.1), ac, 10, seed_, Basis(Vector3(1, 0, 0), deg_to_rad(10.0)))
			_bx(batch, fr, 0.0, 2.2, 1.07, Vector3(slot, 0.07, 0.04), accent, 11, seed_)
		"shopfront":
			var pal := int(dp.get("palette", 0))
			var pc: Array = [accent, TUBES["sodium"], TUBES["turquoise"], Color(1.0, 0.78, 0.5)]
			var sc: Color = pc[(pal + int(seed_ * 7.0) + int(pl["pos"].z)) % 4]
			var wlen := maxf(slot - 0.15, 0.5)
			_bx(batch, fr, 0.0, 0.7, 0.04, Vector3(wlen + 0.14, 1.25, 0.05), Color(0.18, 0.19, 0.2), 12, seed_)
			_bx(batch, fr, 0.0, 0.7, 0.075, Vector3(wlen, 1.1, 0.03), sc * 0.8, 11, seed_)
			_bx(batch, fr, 0.0, 0.08, 0.1, Vector3(wlen + 0.1, 0.12, 0.14), Color(0.3, 0.32, 0.32), 10, seed_)
			if rng.randf() < 0.35:
				_light((fr["p"] as Vector3) + (fr["n"] as Vector3) * 1.0 + Vector3.UP * 0.9, sc, 1.1, 3.2, 0.6)
		"door":
			var dcol: Color = accent if rng.randf() < 0.5 else Color(1.0, 0.78, 0.5)
			_bx(batch, fr, 0.0, 0.85, 0.07, Vector3(1.0, 1.7, 0.14), Color(0.16, 0.17, 0.18), 12, seed_)
			_bx(batch, fr, 0.0, 0.8, 0.15, Vector3(0.7, 1.4, 0.02), dcol * 0.7, 11, seed_)
			_bx(batch, fr, 0.0, 1.78, 0.2, Vector3(0.7, 0.05, 0.12), dcol, 11, seed_)
		"vent_stack":
			var hh := rng.randf_range(0.9, 1.6)
			var p3: Vector3 = pl["pos"]
			batch.add_cylinder(p3 + Vector3(0, hh * 0.5, 0), 0.22, 0.22, hh, Color(0.4, 0.42, 0.42), _cu(seed_, 999.0, 12.0), 8)
			batch.add_cylinder(p3 + Vector3(0, hh + 0.06, 0), 0.34, 0.34, 0.12, Color(0.3, 0.32, 0.32), _cu(seed_, 999.0, 12.0), 8)
			if rng.randf() < 0.5:
				_steam(p3 + Vector3(0, hh + 0.2, 0))
		"roof_tank":
			var p4: Vector3 = pl["pos"]
			var rr := rng.randf_range(0.6, 0.9)
			var th := rng.randf_range(1.1, 1.7)
			batch.add_cylinder(p4 + Vector3(0, 0.5 + th * 0.5, 0), rr, rr, th, Color(0.55, 0.5, 0.44), _cu(seed_, 999.0, 10.0), 10)
			for lx in [-1.0, 1.0]:
				for lz in [-1.0, 1.0]:
					batch.add_box(p4 + Vector3(lx * rr * 0.6, 0.25, lz * rr * 0.6), Vector3(0.1, 0.5, 0.1), dark, _cu(seed_, 999.0, 12.0))
		"roof_ac":
			var p5: Vector3 = pl["pos"]
			for k in rng.randi_range(2, 3):
				batch.add_box(p5 + Vector3(k * 0.9 - 0.9, 0.35, 0.0), Vector3(0.8, 0.7, 0.9), metal, _cu(seed_, 999.0, 10.0))
				batch.add_box(p5 + Vector3(k * 0.9 - 0.9, 0.72, 0.0), Vector3(0.55, 0.05, 0.55), dark, _cu(seed_, 999.0, 12.0))
		"roof_clutter":
			var p11: Vector3 = pl["pos"]
			var kind := rng.randi() % 4
			var yaw := Basis(Vector3.UP, rng.randf() * PI)
			if kind == 0:                                                              # bâche tendue
				var tc: Array = [Color(0.2, 0.34, 0.4), Color(0.45, 0.22, 0.14), Color(0.3, 0.36, 0.22), Color(0.36, 0.36, 0.38)]
				batch.add_box(p11 + Vector3(0, 0.28, 0), Vector3(1.3, 0.5, 1.0), tc[rng.randi() % 4], _cu(seed_, 999.0, 10.0), yaw)
			elif kind == 1:                                                            # fûts
				for k in rng.randi_range(2, 4):
					batch.add_cylinder(p11 + Vector3(rng.randf_range(-0.5, 0.5), 0.3, rng.randf_range(-0.4, 0.4)), 0.2, 0.2, 0.6, Color(0.5, 0.3, 0.16) if k % 2 == 0 else Color(0.2, 0.3, 0.34), _cu(seed_, 999.0, 10.0), 8)
			elif kind == 2:                                                            # lanterneau éclairé
				batch.add_box(p11 + Vector3(0, 0.18, 0), Vector3(1.2, 0.36, 0.8), dark, _cu(seed_, 999.0, 12.0), yaw)
				batch.add_box(p11 + Vector3(0, 0.38, 0), Vector3(1.0, 0.04, 0.6), TUBES["turquoise"] * 0.7, _cu(seed_, 999.0, 11.0), yaw)
			else:                                                                      # faisceau de tuyaux + coude
				for k in 3:
					batch.add_cylinder(p11 + Vector3(0, 0.15 + k * 0.01, -0.3 + k * 0.3), 0.09, 0.09, 1.4, Color(0.42, 0.44, 0.44), _cu(seed_, 999.0, 12.0), 6)
		"antenna":
			var p6: Vector3 = pl["pos"]
			var ah := rng.randf_range(2.4, 4.0)
			batch.add_box(p6 + Vector3(0, ah * 0.5, 0), Vector3(0.06, ah, 0.06), dark, _cu(seed_, 999.0, 12.0))
			batch.add_box(p6 + Vector3(0, ah * 0.7, 0), Vector3(0.9, 0.04, 0.04), dark, _cu(seed_, 999.0, 12.0))
			batch.add_box(p6 + Vector3(0, ah + 0.05, 0), Vector3(0.1, 0.1, 0.1), TUBES["red"], _cu(seed_, 999.0, 11.0))
		"billboard":
			var a: HD2DAnchor = pl["anchor"]
			var n: Vector3 = a.normal
			var t: Vector3 = a.tangent
			var base_p: Vector3 = pl["pos"]
			var bp := base_p + n * 0.55
			for k in [-1.0, 1.0]:
				batch.add_box(bp + t * (1.6 * k) + Vector3(0, 0.6, 0), Vector3(0.1, 1.2, 0.1), dark, _cu(seed_, 999.0, 12.0))
			batch.add_box(bp + Vector3(0, 1.9, 0), Vector3(3.5, 1.7, 0.12) , Color(0.12, 0.13, 0.14), _cu(seed_, 999.0, 12.0), Basis(t, Vector3.UP, n))
			var nm := "neon_h_%d" % SIGN_BIG[rng.randi() % 4]
			_sign_quad(nm, bp + Vector3(0, 1.9, 0) + n * 0.1, Basis(t, Vector3.UP, n), 3.0, 0.2)
		"shop_sign", "shop_sign_big":
			var a2: HD2DAnchor = pl["anchor"]
			var nm2 := "neon_h_%d" % (SIGN_SMALL[rng.randi() % 4] if String(r.id) == "shop_sign" else SIGN_BIG[rng.randi() % 4])
			var base2 := Basis(a2.tangent, Vector3.UP, a2.normal)
			_sign_quad(nm2, (pl["pos"] as Vector3) + a2.normal * 0.06, base2, 2.0, 0.3 if rng.randf() < 0.3 else 0.0)
		"blade_sign":
			var a3: HD2DAnchor = pl["anchor"]
			var nm3 := "neon_v_%d" % rng.randi_range(0, 4)
			var e := _neon(nm3)
			var sz: Vector2 = (e["size"] as Vector2) * 2.0
			var tn := a3.tangent
			var nn := a3.normal
			var pos3: Vector3 = pl["pos"] + nn * 0.85
			_sign_quad(nm3, pos3 + Vector3(0, -sz.y * 0.5, 0), Basis(nn, Vector3.UP, -tn), 2.0, 0.0)
			batch.add_box((pl["pos"] as Vector3) + nn * 0.45, Vector3(0.9, 0.05, 0.05), dark, _cu(seed_, 999.0, 12.0), Basis(tn, Vector3.UP, nn))
		"poster":
			var a4: HD2DAnchor = pl["anchor"]
			_poster_quad((pl["pos"] as Vector3) + a4.normal * 0.025 + Vector3.UP * (rng.randf_range(0.9, 1.5)), Basis(a4.tangent, Vector3.UP, a4.normal), rng.randi_range(0, 7))
		"trash_pile":
			for k in rng.randi_range(3, 6):
				var q := Vector3(rng.randf_range(-0.5, 0.5), 0.0, rng.randf_range(0.0, 0.6))
				if rng.randf() < 0.6:
					_bx(batch, fr, q.x, 0.1, q.z + 0.15, Vector3(0.3, 0.2, 0.3), Color(0.08, 0.08, 0.09), 12, seed_, Basis(Vector3.UP, rng.randf() * TAU))
				else:
					_bx(batch, fr, q.x, 0.15, q.z + 0.15, Vector3(0.36, 0.28, 0.3), Color(0.55, 0.42, 0.28), 10, seed_, Basis(Vector3.UP, rng.randf() * 0.7))
		"dumpster":
			_bx(batch, fr, 0.0, 0.35, 0.4, Vector3(1.2, 0.7, 0.62), Color(0.3, 0.38, 0.34), 10, seed_)
			_bx(batch, fr, 0.0, 0.73, 0.4, Vector3(1.26, 0.05, 0.68), Color(0.2, 0.24, 0.22), 12, seed_)
		"vending":
			_bx(batch, fr, 0.0, 0.62, 0.3, Vector3(0.7, 1.24, 0.55), Color(0.2, 0.22, 0.23), 12, seed_)
			var vc: Color = TUBES["turquoise"] if rng.randf() < 0.5 else TUBES["sodium"]
			_bx(batch, fr, 0.0, 0.72, 0.585, Vector3(0.5, 0.8, 0.02), vc * 0.9, 11, seed_)
			_light((fr["p"] as Vector3) + (fr["n"] as Vector3) * 0.9 + Vector3.UP * 0.8, vc, 0.7, 2.2, 0.5)
		"crates":
			for k in rng.randi_range(2, 4):
				_bx(batch, fr, rng.randf_range(-0.3, 0.3), 0.18 + (k % 2) * 0.36, 0.3 + rng.randf() * 0.1, Vector3(0.42, 0.36, 0.42), Color(0.45, 0.4, 0.3), 10, seed_, Basis(Vector3.UP, rng.randf() * 0.5))
		"frame_prop":
			var q0: Vector3 = pl["pos"]
			var kind2 := rng.randi() % 4
			var yw := Basis(Vector3.UP, rng.randf() * PI)
			if kind2 == 0:                                                             # barrière de chantier
				props.add_box(q0 + Vector3(0, 0.45, 0), Vector3(1.4, 0.7, 0.12), Color(0.55, 0.46, 0.18), _cu(1.0, 999.0, 10.0), yw)
				props.add_box(q0 + Vector3(0, 0.82, 0), Vector3(1.4, 0.05, 0.14), TUBES["sodium"] * 0.7, _cu(1.0, 999.0, 11.0), yw)
			elif kind2 == 1:                                                           # fûts
				for k in 3:
					props.add_cylinder(q0 + Vector3(rng.randf_range(-0.35, 0.35), 0.4, rng.randf_range(-0.3, 0.3)), 0.24, 0.24, 0.8, Color(0.2, 0.3, 0.34) if k % 2 == 0 else Color(0.5, 0.28, 0.14), _cu(1.0, 999.0, 10.0), 8)
			elif kind2 == 2:                                                           # bac de plantes mortes / jardinière
				props.add_box(q0 + Vector3(0, 0.3, 0), Vector3(1.1, 0.6, 0.5), Color(0.34, 0.34, 0.32), _cu(1.0, 999.0, 10.0), yw)
				props.add_box(q0 + Vector3(0, 0.66, 0), Vector3(0.95, 0.14, 0.36), Color(0.14, 0.22, 0.12), _cu(1.0, 999.0, 10.0), yw)
			else:                                                                      # scooter garé
				props.add_box(q0 + Vector3(0, 0.38, 0), Vector3(1.1, 0.5, 0.35), Color(0.22, 0.26, 0.3), _cu(1.0, 999.0, 10.0), yw)
				props.add_box(q0 + Vector3(0, 0.82, 0), Vector3(0.12, 0.5, 0.5), Color(0.15, 0.16, 0.17), _cu(1.0, 999.0, 12.0), yw)
				props.add_box(q0 + Vector3(0.05, 0.62, 0), Vector3(0.1, 0.1, 0.1), TUBES["red"], _cu(1.0, 999.0, 11.0), yw)
		"frame_pole":
			var fp: Vector3 = pl["pos"]
			var fs := signf((pl["anchor"] as HD2DAnchor).normal.x)
			var ph := rng.randf_range(6.8, 8.6)
			props.add_cylinder(fp + Vector3(0, ph * 0.5, 0), 0.11, 0.09, ph, Color(0.3, 0.26, 0.2), _cu(1.0, 999.0, 10.0), 8)
			props.add_box(fp + Vector3(0, ph - 0.5, 0), Vector3(0.12, 0.12, 1.7), Color(0.26, 0.22, 0.18), _cu(1.0, 999.0, 10.0))
			props.add_box(fp + Vector3(0, ph - 0.95, 0), Vector3(0.1, 0.1, 1.2), Color(0.26, 0.22, 0.18), _cu(1.0, 999.0, 10.0))
			props.add_cylinder(fp + Vector3(-fs * 0.35, ph - 1.7, 0), 0.25, 0.25, 0.7, Color(0.38, 0.4, 0.4), _cu(1.0, 999.0, 12.0), 8)
			for k in [-0.8, 0.8]:
				props.add_box(fp + Vector3(0, ph - 0.42, k), Vector3(0.1, 0.1, 0.1), Color(0.75, 0.75, 0.7), _cu(1.0, 999.0, 10.0))
			props.add_box(fp + Vector3(fs * 0.5, 4.0, 0), Vector3(0.05, 0.6, 0.9), TUBES["red"] if rng.randf() < 0.4 else TUBES["sodium"], _cu(1.0, 999.0, 11.0))
		"plaza_core":
			var pc3: Vector3 = pl["pos"]
			props.add_cylinder(pc3 + Vector3(0, 0.12, 0), 2.1, 2.1, 0.24, Color(0.4, 0.42, 0.42), _cu(1.0, 999.0, 10.0), 14)
			props.add_cylinder(pc3 + Vector3(0, 0.3, 0), 1.7, 1.7, 0.12, Color(0.28, 0.3, 0.3), _cu(1.0, 999.0, 12.0), 14)
			for k in 4:
				var ang := k * TAU / 4.0 + 0.4
				props.add_box(pc3 + Vector3(cos(ang) * 1.3, 1.5, sin(ang) * 1.3), Vector3(0.18, 3.0, 0.18), Color(0.36, 0.38, 0.4), _cu(1.0, 999.0, 12.0))
			props.add_cylinder(pc3 + Vector3(0, 3.1, 0), 1.5, 1.5, 0.12, Color(0.22, 0.24, 0.26), _cu(1.0, 999.0, 12.0), 14)
			props.add_cylinder(pc3 + Vector3(0, 3.0, 0), 1.35, 1.35, 0.07, TUBES["turquoise"], _cu(1.0, 999.0, 11.0), 14)
			props.add_box(pc3 + Vector3(0, 4.3, 0), Vector3(0.1, 2.4, 0.1), Color(0.3, 0.32, 0.34), _cu(1.0, 999.0, 12.0))
			props.add_box(pc3 + Vector3(0, 5.6, 0), Vector3(0.14, 0.14, 0.14), TUBES["red"], _cu(1.0, 999.0, 11.0))
			_light(pc3 + Vector3(0, 2.6, 0), TUBES["turquoise"], 2.2, 7.0, 1.2, true)
		"plaza_stall":
			var a6: HD2DAnchor = pl["anchor"]
			var b6 := Basis(a6.tangent, Vector3.UP, a6.normal)
			var p12: Vector3 = pl["pos"]
			var sc6: Color = TUBES["sodium"] if rng.randf() < 0.5 else (TUBES["acid"] if rng.randf() < 0.5 else TUBES["turquoise"])
			props.add_box(p12 + Vector3(0, 0.45, 0), Vector3(1.9, 0.9, 0.7), Color(0.25, 0.27, 0.28), _cu(1.0, 999.0, 10.0), b6)
			props.add_box(p12 + Vector3(0, 2.0, 0), Vector3(2.2, 0.06, 1.2), Color(0.42, 0.2, 0.14) if rng.randf() < 0.5 else Color(0.16, 0.32, 0.34), _cu(1.0, 999.0, 10.0), b6 * Basis(Vector3(1, 0, 0), deg_to_rad(8.0)))
			for k in 3:
				props.add_box(p12 + a6.tangent * (-0.7 + k * 0.7) + Vector3(0, 1.0, 0) + a6.normal * 0.4, Vector3(0.16, 0.16, 0.16), sc6, _cu(1.0, 999.0, 11.0))
			_light(p12 + a6.normal * 0.6 + Vector3(0, 1.8, 0), sc6, 1.3, 3.4, 0.9)
		"stall":
			var scol: Color = TUBES["sodium"] if rng.randf() < 0.5 else TUBES["acid"]
			_bx(batch, fr, 0.0, 0.45, 0.55, Vector3(1.9, 0.9, 0.5), Color(0.25, 0.27, 0.28), 10, seed_)
			_bx(batch, fr, 0.0, 0.92, 0.55, Vector3(2.0, 0.05, 0.6), Color(0.4, 0.42, 0.42), 12, seed_)
			_bx(batch, fr, 0.0, 2.15, 0.7, Vector3(2.1, 0.05, 1.0), Color(0.22, 0.2, 0.18), 10, seed_, Basis(Vector3(1, 0, 0), deg_to_rad(8.0)))
			for k in [-0.9, 0.9]:
				_bx(batch, fr, k, 1.1, 1.15, Vector3(0.05, 2.2, 0.05), Color(0.3, 0.32, 0.32), 12, seed_)
			for k in 3:
				_bx(batch, fr, -0.7 + k * 0.7, 1.95, 0.95, Vector3(0.12, 0.12, 0.12), scol, 11, seed_)
			_light((fr["p"] as Vector3) + (fr["n"] as Vector3) * 0.9 + Vector3.UP * 1.8, scol, 1.4, 3.4, 0.9)
		"steam_vent":
			_bx(batch, fr, 0.0, 0.3, 0.3, Vector3(0.4, 0.6, 0.4), Color(0.4, 0.42, 0.42), 12, seed_)
			_bx(batch, fr, 0.0, 0.63, 0.3, Vector3(0.5, 0.05, 0.5), dark, 12, seed_)
			_steam((fr["p"] as Vector3) + (fr["n"] as Vector3) * 0.3 + Vector3.UP * 0.7)
		"lamp":
			var p7: Vector3 = pl["pos"]
			var s7 := signf((pl["anchor"] as HD2DAnchor).normal.x)
			props.add_box(p7 + Vector3(0, 1.5, 0), Vector3(0.1, 3.0, 0.1), Color(0.5, 0.52, 0.52), _cu(1.0, 999.0, 12.0))
			props.add_box(p7 + Vector3(s7 * 0.35, 3.0, 0), Vector3(0.7, 0.07, 0.07), Color(0.5, 0.52, 0.52), _cu(1.0, 999.0, 12.0))
			var lc := _lamp_color(p7)
			props.add_box(p7 + Vector3(s7 * 0.7, 2.93, 0), Vector3(0.22, 0.1, 0.22), lc, _cu(1.0, 999.0, 11.0))
			_light(p7 + Vector3(s7 * 0.7, 2.7, 0), lc, 3.6, 10.0, 1.6, true)
		"bollard":
			var p8: Vector3 = pl["pos"]
			props.add_cylinder(p8 + Vector3(0, 0.35, 0), 0.1, 0.1, 0.7, Color(0.4, 0.42, 0.42), _cu(1.0, 999.0, 12.0), 6)
			props.add_box(p8 + Vector3(0, 0.74, 0), Vector3(0.14, 0.06, 0.14), TUBES["turquoise"], _cu(1.0, 999.0, 11.0))
		"bench":
			var a5: HD2DAnchor = pl["anchor"]
			var b5 := Basis(a5.tangent, Vector3.UP, a5.normal)
			var p9: Vector3 = pl["pos"]
			props.add_box(p9 + Vector3(0, 0.45, 0), Vector3(1.2, 0.06, 0.4), Color(0.3, 0.32, 0.32), _cu(1.0, 999.0, 12.0), b5)
			props.add_box(p9 + Vector3(0, 0.22, 0), Vector3(1.0, 0.4, 0.14), Color(0.45, 0.47, 0.47), _cu(1.0, 999.0, 10.0), b5)
		"drain_grate":
			var p10: Vector3 = pl["pos"]
			props.add_box(p10 + Vector3(0, 0.012, 0), Vector3(0.6, 0.03, 0.34), Color(0.14, 0.15, 0.16), _cu(1.0, 999.0, 12.0))


## Les modules « de rue » (hôte -1) vont dans le lot global ; les autres dans le maillage de leur bâtiment.
func instantiate(parent: Node3D, bodies: StaticBody3D, occluders: StaticBody3D) -> void:
	root = parent
	var by_host: Dictionary = {}
	var street_pl: Array[Dictionary] = []
	for pl in placements:
		var h: int = (pl["anchor"] as HD2DAnchor).host
		if h < 0:
			street_pl.append(pl)
		else:
			if not by_host.has(h):
				by_host[h] = []
			(by_host[h] as Array).append(pl)
	var mat := facade_material()
	for b in buildings:
		var batch := HD2DMeshBatch.new()
		var tint: Color = b["tint"]
		var seed_: float = b["seed"]
		for v in b["volumes"]:
			var mn: Vector3 = v["min"]
			var mx: Vector3 = v["max"]
			var code: float = float(int(v["variant"]) + 16 * int(v["pal"]))
			var top_y: float = mx.y
			batch.add_box((mn + mx) * 0.5, mx - mn, tint, Color(seed_, top_y, code, float(v["bay"])))
			for body_parent in [bodies, occluders]:
				var cs := CollisionShape3D.new()
				var bs := BoxShape3D.new()
				bs.size = mx - mn
				cs.shape = bs
				cs.position = (mn + mx) * 0.5
				(body_parent as Node).add_child(cs)
		for pl in by_host.get(int(b["id"]), []):
			build_module(pl, batch, b)
		var mi := MeshInstance3D.new()
		mi.mesh = batch.commit()
		mi.material_override = mat
		mi.name = "B%d_%s" % [int(b["id"]), String(b["type"])]
		parent.add_child(mi)
	for pl in street_pl:
		build_module(pl, props, {})
	build_string_lights()
	build_yards()
	build_bridges()
	build_alley_bridges()
	build_cables()
	var pm := MeshInstance3D.new()
	pm.mesh = props.commit()
	pm.material_override = mat
	pm.name = "StreetProps"
	parent.add_child(pm)


# ---------------------------------------------------------------- guirlandes (entre lampadaires) : détail à hauteur d'homme

func build_string_lights() -> void:
	var lamps: Array = []
	for pl in placements:
		if String((pl["rule"] as HD2DPlacementRule).id) == "lamp":
			lamps.append(pl["pos"] as Vector3)
	var cols := [TUBES["sodium"], TUBES["turquoise"], Color(1.0, 0.78, 0.5), TUBES["acid"]]
	for i in lamps.size():
		for j in range(i + 1, lamps.size()):
			var a: Vector3 = lamps[i]
			var b2: Vector3 = lamps[j]
			var d := a.distance_to(b2)
			if d < 3.0 or d > 9.0 or rng.randf() > 0.55:
				continue
			var col: Color = cols[rng.randi() % cols.size()]
			var n := int(d / 0.45)
			for k in range(1, n):
				var t := float(k) / n
				var pt := a.lerp(b2, t)
				pt.y = 3.15 - sin(t * PI) * 0.55
				props.add_box(pt, Vector3(0.09, 0.09, 0.09), col, _cu(4.0, 999.0, 11.0))
				if k % 2 == 0:
					props.add_box(pt + Vector3(0, 0.04, 0), Vector3(0.02, 0.02, 0.02), Color(0.05, 0.05, 0.05), _cu(4.0, 999.0, 12.0))


# ---------------------------------------------------------------- cours (lots sans bâtiment)

func build_yards() -> void:
	var cols := [Color(0.5, 0.2, 0.14), Color(0.16, 0.34, 0.36), Color(0.3, 0.34, 0.2), Color(0.42, 0.4, 0.34), Color(0.2, 0.24, 0.3)]
	for y in yards:
		var c: Vector2 = y["center"]
		var hf: Vector2 = y["half"]
		var cap: float = y["cap"]
		var n := rng.randi_range(2, 5)
		for k in n:
			var sz := Vector3(rng.randf_range(1.0, 2.2), rng.randf_range(0.8, 1.2), rng.randf_range(2.4, 3.6))
			var x := c.x + rng.randf_range(-hf.x + sz.x, hf.x - sz.x) * 0.9
			var z := c.y + rng.randf_range(-hf.y + sz.z * 0.5, hf.y - sz.z * 0.5)
			var gh: float = city.terrain.height_at(x, z)
			var stack := 1 + (1 if (cap > sz.y * 2.0 + 0.4 and rng.randf() < 0.45) else 0)
			var col: Color = cols[rng.randi() % cols.size()]
			for lv in stack:
				props.add_box(Vector3(x, gh + sz.y * (0.5 + lv), z), sz, col * rng.randf_range(0.8, 1.05), _cu(5.0, 999.0, 10.0), Basis(Vector3.UP, 0.0 if lv == 0 else rng.randf_range(-0.05, 0.05)))
			for ribs in range(-2, 3):                                    # nervures de conteneur
				props.add_box(Vector3(x + ribs * sz.x * 0.18, gh + sz.y * stack * 0.5, z + sz.z * 0.505), Vector3(0.05, sz.y * stack * 0.92, 0.02), col * 0.6, _cu(5.0, 999.0, 12.0))
		# clôture basse sur le front de rue
		var side: float = y["side"]
		var fx: float = c.x - side * (-hf.x) * -1.0 if false else (c.x + hf.x if side < 0.0 else c.x - hf.x)
		var gh2: float = city.terrain.height_at(fx, c.y)
		props.add_box(Vector3(fx, gh2 + 0.45, c.y), Vector3(0.06, 0.9, hf.y * 2.0), Color(0.3, 0.32, 0.32), _cu(5.0, 999.0, 12.0))
		props.add_box(Vector3(fx, gh2 + 0.9, c.y), Vector3(0.1, 0.05, hf.y * 2.0), Color(0.36, 0.38, 0.38), _cu(5.0, 999.0, 12.0))
		for _k in 2:
			_light(Vector3(c.x, 1.6, c.y + rng.randf_range(-hf.y, hf.y)), TUBES["sodium"], 0.9, 3.0, 0.5)


# ---------------------------------------------------------------- passerelles et câbles

func _street_face(side: float, z: float, min_top: float) -> Dictionary:
	# face de bâtiment côté rue couvrant z, la plus proche de l'axe, assez haute
	var best := {}
	var best_d := INF
	for b in buildings:
		if float(b["side"]) != side or int(b["row"]) != 0:
			continue
		for v in b["volumes"]:
			var mn: Vector3 = v["min"]
			var mx: Vector3 = v["max"]
			if z < mn.z + 0.3 or z > mx.z - 0.3 or mx.y < min_top:
				continue
			var xf: float = mx.x if side < 0.0 else mn.x
			var d: float = absf(xf - float(city.path_x(z)))
			if d < best_d:
				best_d = d
				best = {"x": xf, "top": mx.y, "b": b}
	return best


func build_bridges() -> void:
	bridges.clear()
	var z := 3.0
	var last_z := -99.0
	while z < 12.0 and bridges.size() < 2:
		z += 1.5
		if z - last_z < 6.0 or _feature_at(city.path_x(z), z) != "":
			continue
		var lv := rng.randi_range(3, 5)
		var yb := GROUND_H + lv * FLOOR_H
		var w := _street_face(-1.0, z, yb + 2.0)
		var e := _street_face(1.0, z, yb + 2.0)
		if w.is_empty() or e.is_empty():
			continue
		var xw: float = w["x"]
		var xe: float = e["x"]
		var gap := xe - xw
		if gap < 5.0 or gap > 20.0:
			continue
		var span_c := Vector2((xw + xe) * 0.5, z)
		if director.enabled and director.clearance(span_c, Vector2(gap * 0.5, 0.9)) < yb + 1.9:
			continue
		var gh: float = city.terrain.height_at(span_c.x, z)
		var c := Vector3(span_c.x, gh + yb + 1.0, z)
		props.add_box(c, Vector3(gap + 0.3, 1.9, 1.5), Color(0.3, 0.32, 0.33), _cu(2.0, 999.0, 12.0))
		for sgn in [-1.0, 1.0]:                                                       # bandes vitrées éclairées sur les deux longs côtés
			props.add_box(c + Vector3(0, 0.1, sgn * 0.76), Vector3(gap - 0.8, 0.5, 0.03), TUBES["turquoise"] if rng.randf() < 0.6 else Color(1.0, 0.78, 0.5), _cu(2.0, 999.0, 11.0))
		for k in [0.2, 0.5, 0.8]:                                                     # entretoises sous la passerelle
			var px: float = xw + gap * float(k)
			props.add_box(Vector3(px, gh + yb - 0.5, z), Vector3(0.12, 1.2, 1.5), Color(0.25, 0.27, 0.28), _cu(2.0, 999.0, 12.0))
		bridges.append({"z": z, "level": lv, "gap": gap})
		last_z = z


## Passerelles au-dessus des ruelles : relient deux volumes qui se font face de part et d'autre de la ruelle (même côté, même rangée), à une
## hauteur où les deux sont assez hauts ; refusées si le directeur y voit un blocage du tube de visibilité.
func build_alley_bridges() -> void:
	for al in city.ALLEYS:
		var az: float = al["z"]
		var side: float = al["side"]
		var best := {}
		for ba in buildings:
			if float(ba["side"]) != side:
				continue
			for va in ba["volumes"]:
				var amn: Vector3 = va["min"]
				var amx: Vector3 = va["max"]
				if absf(amx.z - (az - city.ALLEY_HALF)) > 3.6 or amx.y < GROUND_H + 4 * FLOOR_H:
					continue
				for bb in buildings:
					if float(bb["side"]) != side or bb == ba:
						continue
					for vb in bb["volumes"]:
						var bmn: Vector3 = vb["min"]
						var bmx: Vector3 = vb["max"]
						if absf(bmn.z - (az + city.ALLEY_HALF)) > 3.6 or bmx.y < GROUND_H + 4 * FLOOR_H:
							continue
						var x0 := maxf(amn.x, bmn.x)
						var x1 := minf(amx.x, bmx.x)
						if x1 - x0 < 1.4:
							continue
						var top := minf(amx.y, bmx.y)
						var score := (x1 - x0) + top * 0.1
						if best.is_empty() or score > float(best["score"]):
							best = {"x": (x0 + x1) * 0.5, "z0": amx.z, "z1": bmn.z, "top": top, "score": score}
		if best.is_empty():
			continue
		var lv := rng.randi_range(3, maxi(3, int((float(best["top"]) - GROUND_H - 2.6) / FLOOR_H)))
		var yb := GROUND_H + lv * FLOOR_H
		var xm: float = best["x"]
		var zm := (float(best["z0"]) + float(best["z1"])) * 0.5
		var len: float = float(best["z1"]) - float(best["z0"]) + 0.3
		if director.enabled and director.clearance(Vector2(xm, zm), Vector2(0.9, len * 0.5)) < yb + 1.9:
			continue
		var gh: float = city.terrain.height_at(xm, zm)
		var c := Vector3(xm, gh + yb + 0.9, zm)
		props.add_box(c, Vector3(1.5, 1.8, len), Color(0.3, 0.32, 0.33), _cu(2.0, 999.0, 12.0))
		for sgn in [-1.0, 1.0]:
			props.add_box(c + Vector3(sgn * 0.76, 0.1, 0), Vector3(0.03, 0.5, len - 0.6), TUBES["turquoise"] if rng.randf() < 0.6 else Color(1.0, 0.78, 0.5), _cu(2.0, 999.0, 11.0))
		props.add_box(Vector3(xm, gh + yb - 0.2, zm), Vector3(1.7, 0.2, len), Color(0.2, 0.22, 0.23), _cu(2.0, 999.0, 12.0))
		bridges.append({"z": zm, "level": lv, "gap": len, "alley": true})


## Câbles : chaque câble relie deux ancrages crédibles : le haut d'un lampadaire et un point de façade à un étage accessible, ou deux façades
## se faisant face quand les deux sont assez hautes. Affaissement en chaînette, brins parallèles.
func build_cables() -> void:
	cables = 0
	var dark := Color(0.04, 0.045, 0.05)
	var runs: Array[Array] = []                                                   # [Vector3 départ, Vector3 arrivée]
	for pl in placements:
		if String((pl["rule"] as HD2DPlacementRule).id) != "lamp" or rng.randf() > 0.65:
			continue
		var lp: Vector3 = pl["pos"]
		var side := -1.0 if lp.x < float(city.path_x(lp.z)) else 1.0
		var f := _street_face(side, lp.z, 6.5)
		if f.is_empty():
			continue
		var fy := rng.randf_range(5.0, minf(8.5, float(f["top"]) - 0.6))
		var gh: float = city.terrain.height_at(float(f["x"]), lp.z)
		runs.append([lp + Vector3(0, 3.1, 0), Vector3(float(f["x"]) - side * -0.1 * 0.0 + (-0.05 if side < 0.0 else 0.05) * -1.0, gh + fy, lp.z + rng.randf_range(-0.8, 0.8))])
	var z := 12.0
	while z < 62.0:                                                               # façade <-> façade : au-dessus de la rue, là où les deux côtés sont hauts
		z += rng.randf_range(4.0, 7.0)
		var y := rng.randf_range(6.5, 11.0)
		var w := _street_face(-1.0, z, y + 1.0)
		var e := _street_face(1.0, z, y + 1.0)
		if w.is_empty() or e.is_empty() or _feature_at(city.path_x(z), z) != "":
			continue
		var gh2: float = city.terrain.height_at(float(city.path_x(z)), z)
		runs.append([Vector3(float(w["x"]) + 0.1, gh2 + y, z), Vector3(float(e["x"]) - 0.1, gh2 + y, z)])
	for r in runs:
		var a0: Vector3 = r[0]
		var a1: Vector3 = r[1]
		var strands := rng.randi_range(1, 3)
		for sidx in strands:
			var off := Vector3(0, -sidx * 0.1, sidx * 0.25)
			var prev := a0 + off
			var sag := rng.randf_range(0.4, 0.9)
			for i in range(1, 9):
				var t := i / 8.0
				var p := a0.lerp(a1, t) + off - Vector3(0, sin(t * PI) * sag, 0)
				var seg := p - prev
				if seg.length() > 0.01:
					props.add_box((p + prev) * 0.5, Vector3(0.035, 0.035, seg.length() + 0.02), dark, _cu(3.0, 999.0, 12.0), Basis.looking_at(seg.normalized(), Vector3.UP))
				prev = p
		cables += strands


func boxes() -> Array[AABB]:
	var out: Array[AABB] = []
	for b in buildings:
		for v in b["volumes"]:
			out.append(AABB(v["min"], (v["max"] as Vector3) - (v["min"] as Vector3)))
	return out


# ---------------------------------------------------------------- orchestration

func generate(parent: Node3D, bodies: StaticBody3D, occluders: StaticBody3D, p_renderer) -> void:
	renderer = p_renderer
	build_districts()
	plan_lots()
	for b in buildings:
		compose(b)
		emit_anchors(b)
	emit_street_anchors()
	if director.enabled:
		emit_framing_anchors()
	place_all()
	instantiate(parent, bodies, occluders)
	stats["buildings"] = buildings.size()
	stats["anchors"] = anchors.count()
	stats["bridges"] = bridges.size()
	stats["cables"] = cables
	var per_type: Dictionary = {}
	var roles: Dictionary = {}
	for b in buildings:
		per_type[String(b["type"])] = int(per_type.get(String(b["type"]), 0)) + 1
		roles[String(b["role"])] = int(roles.get(String(b["role"]), 0)) + 1
	stats["districts"] = per_type
	stats["roles"] = roles
