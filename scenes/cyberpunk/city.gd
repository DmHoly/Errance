extends Node3D
## Biome cyberpunk : même moteur HD-2D, autre direction artistique (béton, bitume mouillé, sodium, néons turquoise, zones très sombres).
## La composition est pilotée par HD2DArtDirector : hauteurs plafonnées par le tube de visibilité caméra -> parcours, masses de volumes
## cohérentes, rythme étroit / dense / ouvert, bâtiments de premier plan en cadrage.
## Options (après « -- ») : --seed=N  --light=cyber_night|cyber_dusk|cyber_day  --at=x,z  --capture=…  --perf=N  --walk=dossier:images:pas

const W := 80
const D := 72
const RES := 2
const STREET_HALF := 3.0
const SIDEWALK := 1.3
const FLOOR_H := 1.3
const GROUND_H := 1.9
const PLAZA_Z := 34.0
const PLAZA_R := Vector2(10.0, 6.5)
const ALLEY_HALF := 1.7
const ALLEYS := [{"z": 50.0, "side": 1.0}, {"z": 22.0, "side": -1.0}]
const ROW_START := [4.9, 14.4, 26.0]
const ROW_DEPTH := [9.0, 11.2, 14.0]
const ROW_HEIGHT := [1.0, 1.35, 1.8]
const TUBE_NAMES := ["turquoise", "sodium", "acid", "red", "white"]

var renderer: HD2DRenderer
var cam: HD2DCamera
var terrain: HD2DTerrain
var player: CharacterBody3D
var occlusion: HD2DOcclusionManager
var director: HD2DArtDirector
var seed_value := 7

var _rng := RandomNumberGenerator.new()
var _kinds := PackedByteArray()
var _bodies: StaticBody3D
var _occ_bodies: StaticBody3D
var _facade_mats: Array[ShaderMaterial] = []
var _buildings: Array[Dictionary] = []           # {center, half, floors, height, row, side, style}
var _boxes: Array[AABB] = []
var _lights_budget := 36
var _rain: GPUParticles3D
var _sign_cache: Dictionary = {}
var _why: Dictionary = {}


func _ready() -> void:
	seed_value = int(_arg("--seed=", "7"))
	_rng.seed = seed_value
	_build_renderer()
	_build_terrain()
	_bodies = StaticBody3D.new()
	_bodies.name = "Colliders"
	add_child(_bodies)
	_occ_bodies = StaticBody3D.new()
	_occ_bodies.name = "Occluders"
	_occ_bodies.collision_layer = 8
	_occ_bodies.collision_mask = 0
	add_child(_occ_bodies)
	_setup_director()
	_plan_buildings()
	print(_plan_stats(), " ", _why)
	_build_buildings()
	_build_street_furniture()
	_build_cables()
	_build_player()
	_build_camera()
	_build_atmosphere()
	var dbg := HD2DDebugPanel.new()
	dbg.name = "Debug"
	add_child(dbg)
	dbg.setup(renderer, cam)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--at="):
			var xz := a.substr(5).split(",")
			player.position = Vector3(float(xz[0]), terrain.height_at(float(xz[0]), float(xz[1])) + 0.3, float(xz[1]))
			cam._update(0.0, true)
	var preset := _arg("--light=", "")
	if preset != "":
		renderer.set_lighting_preset(preset)
	var capture := HD2DCapture.new()
	add_child(capture)
	capture.run_if_requested(_apply_shot)
	_run_diagnostics()


func _arg(prefix: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _apply_shot(h: float) -> void:
	renderer.set_lighting_preset("cyber_day" if h < 15.0 else ("cyber_dusk" if h < 20.0 else "cyber_night"))


# ---------------------------------------------------------------- rendu

func _build_renderer() -> void:
	renderer = HD2DRenderer.new()
	renderer.name = "Renderer"
	var rp := HD2DRenderProfile.new()
	rp.profile_name = "cyberpunk"
	rp.fog_density = 0.012
	rp.fog_aerial_perspective = 0.35
	rp.volumetric_fog_density = 0.016
	rp.volumetric_fog_anisotropy = 0.35
	rp.volumetric_fog_length = 70.0
	rp.ssr_enabled = true
	rp.ssr_max_steps = 96
	rp.ssr_fade_in = 0.12
	rp.ssr_fade_out = 2.5
	rp.ssr_depth_tolerance = 0.25
	rp.ssao_radius = 1.6
	rp.ssao_intensity = 2.2
	rp.dof_amount = 0.3
	rp.dof_far_start = 1.1
	rp.dof_far_transition = 1.4
	rp.dof_near_end = 0.5
	rp.dof_near_transition = 0.4
	rp.glow_intensity = 0.85
	rp.glow_bloom = 0.06
	rp.glow_hdr_threshold = 0.95
	rp.exposure = 0.95
	rp.contrast = 1.1
	rp.vignette = 0.3
	renderer.render_profile = rp
	renderer.lighting_profile = HD2DLightingPresets.make("cyber_night")
	add_child(renderer)
	renderer.set_lighting_preset("cyber_night")


# ---------------------------------------------------------------- tracé et sol

func path_x(z: float) -> float:
	return 40.0 + 3.0 * sin(z * 0.11 + 0.4) + 1.1 * sin(z * 0.29 + 2.0)


func _plaza_e(x: float, z: float) -> float:
	var c := path_x(PLAZA_Z)
	return pow((x - c) / PLAZA_R.x, 2.0) + pow((z - PLAZA_Z) / PLAZA_R.y, 2.0)


func _kind_at(x: float, z: float) -> int:
	var px := path_x(z)
	var d := absf(x - px)
	var e := _plaza_e(x, z)
	if e < 1.0:
		if e > 0.25 and (int(floor(x / 2.0)) * 7 + int(floor(z / 2.0)) * 13) % 11 == 0:
			return 3
		return 2
	if e < 1.3:
		return 1
	if d < STREET_HALF:
		return 0
	if d < STREET_HALF + SIDEWALK:
		return 1
	for a in ALLEYS:
		var inside: bool = (x - px) * float(a["side"]) > 0.0
		if inside and absf(z - float(a["z"])) < ALLEY_HALF:
			return 0
		if inside and absf(z - float(a["z"])) < ALLEY_HALF + 1.0:
			return 1
	return 2


func _ground_h(x: float, z: float) -> float:
	var k := _kind_at(x, z)
	return 0.14 if k == 1 else (0.08 if k == 2 or k == 3 else 0.0)


func _build_terrain() -> void:
	var nx := W * RES + 1
	var nz := D * RES + 1
	var hs := PackedFloat32Array()
	hs.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			hs[iz * nx + ix] = _ground_h(float(ix) / RES, float(iz) / RES)
	_kinds.resize(W * D)
	var img := Image.create(W, D, false, Image.FORMAT_R8)
	for z in D:
		for x in W:
			var k := _kind_at(x + 0.5, z + 0.5)
			_kinds[z * W + x] = k
			img.set_pixel(x, z, Color(k / 255.0, 0, 0))
	var top := ShaderMaterial.new()
	top.shader = load("res://addons/hd2d/shaders/city_ground.gdshader")
	top.set_shader_parameter("kind_map", ImageTexture.create_from_image(img))
	top.set_shader_parameter("map_size", Vector2(W, D))
	var names := ["asphalt", "sidewalk", "concrete", "grate"]
	for i in names.size():
		var dir := "res://assets/textures/%s/" % names[i]
		top.set_shader_parameter("alb%d" % i, HD2DMaterials.load_texture(dir + "albedo.png", true))
		top.set_shader_parameter("nrm%d" % i, HD2DMaterials.load_texture(dir + "normal.png", true))
	var pimg := Image.create(1, D * 10, false, Image.FORMAT_RF)         # axe de la rue par rangée de 0,1 unité : marquage routier dans le shader
	for r in D * 10:
		pimg.set_pixel(0, r, Color(path_x(r / 10.0 + 0.05), 0, 0))
	top.set_shader_parameter("path_tex", ImageTexture.create_from_image(pimg))
	top.set_shader_parameter("street_half", STREET_HALF)
	top.set_shader_parameter("uv_scale", Vector4(1.0 / HD2DMaterials.world_size("asphalt"), 1.0 / HD2DMaterials.world_size("sidewalk"),
			1.0 / HD2DMaterials.world_size("concrete"), 1.0 / HD2DMaterials.world_size("grate")))
	terrain = HD2DTerrain.new()
	terrain.name = "Terrain"
	terrain.material = top
	terrain.setup(W, D, RES, hs)
	add_child(terrain)
	terrain.build()


# ---------------------------------------------------------------- direction artistique

func _setup_director() -> void:
	director = HD2DArtDirector.new(seed_value)
	director.enabled = not OS.get_cmdline_user_args().has("--nodirector")
	var prof := _camera_profile()
	director.configure_camera(prof, 1.0)
	director.tube_margin = 1.8
	director.zones = [
		{"z0": 0.0, "z1": 14.0, "kind": "skyline", "height": 1.5, "gap": 0.0},
		{"z0": 14.0, "z1": 28.0, "kind": "dense", "height": 1.15, "gap": 0.05},
		{"z0": 28.0, "z1": 40.0, "kind": "open", "height": 0.7, "gap": 0.3},        # place : volumes bas, espace négatif
		{"z0": 40.0, "z1": 50.0, "kind": "narrow", "height": 1.0, "gap": 0.0},
		{"z0": 50.0, "z1": 64.0, "kind": "gate", "height": 1.05, "gap": 0.12},       # entrée : cadrage par les volumes hauts à gauche
		{"z0": 64.0, "z1": D + 1.0, "kind": "dense", "height": 1.0, "gap": 0.1},
	]
	var pts := PackedVector2Array()
	var z := 10.0
	while z < 62.0:
		for off in [-2.0, 0.0, 2.0]:
			pts.append(Vector2(path_x(z) + off, z))
		z += 1.5
	var pc := Vector2(path_x(PLAZA_Z), PLAZA_Z)
	for ix in range(-4, 5):
		for iz in range(-2, 3):
			var p := pc + Vector2(ix * 2.2, iz * 2.4)
			if _plaza_e(p.x, p.y) < 1.0:
				pts.append(p)
	for a in ALLEYS:
		var az: float = a["z"]
		for k in 6:
			pts.append(Vector2(path_x(az) + float(a["side"]) * (3.0 + k * 2.0), az))
	director.set_navigable(pts)


func _camera_profile() -> HD2DCameraProfile:
	var p := HD2DCameraProfile.new()
	p.pitch_deg = 38.0
	p.yaw_deg = 30.0
	p.distance = 31.0
	p.fov = 26.0
	p.follow_speed = 6.0
	return p


func _lot_blocked(center: Vector2, half: Vector2, row: int) -> bool:
	var px := path_x(center.y)
	var side := signf(center.x - px)
	for a in ALLEYS:
		if side == float(a["side"]) and absf(center.y - float(a["z"])) < half.y + ALLEY_HALF + 1.2:
			return true
	if row == 0:
		for ix in [-1.0, 0.0, 1.0]:
			for iz in [-1.0, 0.0, 1.0]:
				if _plaza_e(center.x + half.x * ix, center.y + half.y * iz) < 1.18:
					return true
	return false


func _plan_buildings() -> void:
	_buildings.clear()
	for side in [-1.0, 1.0]:
		for row in 3:
			var z := 3.0
			while z < D - 1.0:
				var lw := _rng.randf_range(5.0, 9.0)
				var zc := z + lw * 0.5
				z += lw
				var depth: float = float(ROW_DEPTH[row]) * _rng.randf_range(0.9, 1.0)
				var cx: float = path_x(zc) + float(side) * (float(ROW_START[row]) + depth * 0.5)
				var center := Vector2(cx, zc)
				var half := Vector2(depth * 0.5, lw * 0.5 - 0.15)
				if cx - half.x < -1.0 or cx + half.x > W + 1.0:
					continue
				var zn := director.zone_at(zc)
				if row == 0 and _rng.randf() < float(zn["gap"]):
					_why["gap"] = _why.get("gap", 0) + 1
					continue
				if _lot_blocked(center, half, row):
					_why["blocked%d" % row] = _why.get("blocked%d" % row, 0) + 1
					continue
				var m := director.mass(cx, zc)
				var floors := int(round(lerpf(4.0, 12.0, m) * float(zn["height"]) * float(ROW_HEIGHT[row]) * _rng.randf_range(0.88, 1.12)))
				# cadrage : les volumes d'entrée du côté opposé à la caméra montent haut et encadrent la scène
				if director.enabled and row == 0 and zc > 50.0 and side < 0.0:
					floors = maxi(floors, 12)
				var cap := director.clearance(center, half)
				var h := GROUND_H + floors * FLOOR_H
				var shed := false
				if h > cap:
					floors = int(floor((cap - GROUND_H) / FLOOR_H))
					if floors < 2:
						# côté caméra, collé au parcours : volume bas (kiosque, atelier, conteneurs) au lieu d'un immeuble qui masquerait le héros
						if row == 0 and cap >= GROUND_H:
							floors = 0
							h = clampf(cap, GROUND_H, GROUND_H + 0.5)
							shed = true
						else:
							continue                                   # lot laissé vide : espace négatif
					else:
						h = GROUND_H + floors * FLOOR_H
				_buildings.append({"center": center, "half": half, "floors": floors, "height": h, "row": row, "side": side,
						"style": 0 if _rng.randf() < 0.7 else 1, "seed": _rng.randf_range(0.0, 8.0), "shed": shed})


func _plan_stats() -> String:
	var out := "lots : %d" % _buildings.size()
	for side in [-1.0, 1.0]:
		for row in 3:
			var n := 0
			var hs := 0.0
			for b in _buildings:
				if float(b["side"]) == side and int(b["row"]) == row:
					n += 1
					hs += float(b["height"])
			out += " | cote %+d rangee %d : %d (h moy %.1f)" % [int(side), row, n, hs / maxi(n, 1)]
	return out


func _facade_material(style: int) -> ShaderMaterial:
	while _facade_mats.size() < 2:
		var m := ShaderMaterial.new()
		m.shader = load("res://addons/hd2d/shaders/facade.gdshader")
		var wall := "concrete" if _facade_mats.is_empty() else "metal_plate"
		m.set_shader_parameter("wall_tex", HD2DMaterials.load_texture("res://assets/textures/%s/albedo.png" % wall, true))
		m.set_shader_parameter("wall_nrm", HD2DMaterials.load_texture("res://assets/textures/%s/normal.png" % wall, true))
		m.set_shader_parameter("metal_tex", HD2DMaterials.load_texture("res://assets/textures/metal_plate/albedo.png", true))
		m.set_shader_parameter("wall_scale", 1.0 / HD2DMaterials.world_size(wall))
		_facade_mats.append(m)
	return _facade_mats[style]


func _tri_mat(tex: String, tint := Color.WHITE, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = HD2DMaterials.load_texture("res://assets/textures/%s/albedo.png" % tex, true)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / HD2DMaterials.world_size(tex)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.roughness = rough
	m.metallic = metal
	return m


func _box(pos: Vector3, size: Vector3, mat: Material, node_name := "", parent: Node = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if node_name != "":
		mi.name = node_name
	(parent if parent else self).add_child(mi)
	return mi


func _build_buildings() -> void:
	var roof_mat := _tri_mat("metal_plate", Color(0.7, 0.72, 0.72), 0.55, 0.5)
	for i in _buildings.size():
		var b := _buildings[i]
		var c: Vector2 = b["center"]
		var hf: Vector2 = b["half"]
		var h: float = b["height"]
		var tint_k := _rng.randf_range(0.82, 1.05)
		var warm := _rng.randf() < 0.5
		var tint := Color(tint_k * (1.04 if warm else 0.94), tint_k, tint_k * (0.94 if warm else 1.06))
		var body := _box(Vector3(c.x, h * 0.5 - 0.15, c.y), Vector3(hf.x * 2.0, h + 0.3, hf.y * 2.0), _facade_material(int(b["style"])), "B%d" % i)
		body.set_instance_shader_parameter("seed", float(b["seed"]))
		body.set_instance_shader_parameter("top_y", h)
		body.set_instance_shader_parameter("base_tint", Vector3(tint.r, tint.g, tint.b))
		var top := h
		if int(b["floors"]) >= 9:                                       # retrait : silhouette en gradins
			var th := FLOOR_H * 3.0
			var tier := _box(Vector3(c.x, h + th * 0.5, c.y), Vector3(hf.x * 1.5, th, hf.y * 1.5), _facade_material(int(b["style"])), "T%d" % i)
			tier.set_instance_shader_parameter("seed", float(b["seed"]) + 1.7)
			tier.set_instance_shader_parameter("top_y", h + th)
			tier.set_instance_shader_parameter("base_tint", Vector3(tint.r, tint.g, tint.b))
			top = h + th
		_rooftop(c, hf, top, roof_mat, i)
		_boxes.append(AABB(Vector3(c.x - hf.x, 0.0, c.y - hf.y), Vector3(hf.x * 2.0, top, hf.y * 2.0)))
		for body_parent in [_bodies, _occ_bodies]:
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(hf.x * 2.0, top, hf.y * 2.0)
			cs.shape = bs
			cs.position = Vector3(c.x, top * 0.5, c.y)
			(body_parent as Node).add_child(cs)
		if int(b["row"]) == 0 and (int(b["floors"]) >= 3 or bool(b["shed"])):
			_add_signs(b, i)


func _rooftop(c: Vector2, hf: Vector2, top: float, mat: Material, idx: int) -> void:
	var n := _rng.randi_range(1, 3)
	for k in n:
		var p := Vector3(c.x + _rng.randf_range(-hf.x * 0.6, hf.x * 0.6), top, c.y + _rng.randf_range(-hf.y * 0.6, hf.y * 0.6))
		match _rng.randi_range(0, 2):
			0:
				_box(p + Vector3(0, 0.3, 0), Vector3(_rng.randf_range(0.8, 1.4), 0.6, _rng.randf_range(0.6, 1.0)), mat)
			1:
				var cm := CylinderMesh.new()
				cm.top_radius = 0.5
				cm.bottom_radius = 0.5
				cm.height = 1.1
				var mi := MeshInstance3D.new()
				mi.mesh = cm
				mi.material_override = mat
				mi.position = p + Vector3(0, 0.55, 0)
				add_child(mi)
			_:
				_box(p + Vector3(0, 1.4, 0), Vector3(0.06, 2.8, 0.06), mat)


# ---------------------------------------------------------------- enseignes

func _sign_tex(name: String) -> Dictionary:
	if _sign_cache.has(name):
		return _sign_cache[name]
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
	var e := {"tex": tex, "mat": mat, "color": best, "size": Vector2(img.get_width(), img.get_height()) / 32.0}
	_sign_cache[name] = e
	return e


func _place_sign(name: String, pos: Vector3, yaw_deg: float, scale: float, flicker := 0.0, light := true) -> void:
	var e := _sign_tex(name)
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = (e["size"] as Vector2) * scale
	mi.mesh = q
	var m := (e["mat"] as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter("flicker", flicker)
	m.set_shader_parameter("phase", _rng.randf() * 100.0)
	mi.material_override = m
	mi.position = pos
	mi.rotation_degrees = Vector3(0, yaw_deg, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if light and _lights_budget > 0:
		_lights_budget -= 1
		var l := OmniLight3D.new()
		l.light_color = e["color"]
		l.omni_range = 4.2 * scale * 0.7 + 1.5
		l.light_energy = 1.7
		l.light_volumetric_fog_energy = 1.0
		l.shadow_enabled = false
		l.position = pos + Vector3(0, 0, 0) + mi.global_transform.basis.z * 0.0
		var nrm := Basis(Vector3.UP, deg_to_rad(yaw_deg)) * Vector3(0, 0, 1)
		l.position = pos + nrm * 0.7
		add_child(l)
		renderer.register_local_light(l, 1.7)


func _add_signs(b: Dictionary, idx: int) -> void:
	var c: Vector2 = b["center"]
	var hf: Vector2 = b["half"]
	var side: float = b["side"]
	var facade_x: float = c.x - side * hf.x                         # plan de façade côté rue
	var yaw := 90.0 if side < 0.0 else -90.0                       # la normale regarde la rue
	if _rng.randf() < 0.8:
		var nm := "neon_h_%d" % _rng.randi_range(0, 7)
		_place_sign(nm, Vector3(facade_x - side * 0.03, GROUND_H + 0.55 + (_sign_tex(nm)["size"] as Vector2).y, c.y + _rng.randf_range(-hf.y * 0.4, hf.y * 0.4)),
				yaw, 2.0, 0.35 if _rng.randf() < 0.3 else 0.0)
	if _rng.randf() < 0.8 and int(b["floors"]) >= 5:                 # enseigne en drapeau, perpendiculaire à la façade : face à la caméra
		var nm2 := "neon_v_%d" % _rng.randi_range(0, 4)
		var sz := (_sign_tex(nm2)["size"] as Vector2) * 2.0
		var px := facade_x - side * 0.75
		var py := _rng.randf_range(3.4, 5.5) + sz.y * 0.5
		var pz := c.y + _rng.randf_range(-hf.y * 0.5, hf.y * 0.5)
		_place_sign(nm2, Vector3(px, py, pz), 0.0, 2.0, 0.0)
		_box(Vector3(facade_x - side * 0.4, py + sz.y * 0.3, pz - 0.02), Vector3(0.8, 0.05, 0.05), _tri_mat("metal_plate", Color(0.5, 0.52, 0.52), 0.5, 0.6))


# ---------------------------------------------------------------- mobilier urbain, câbles

func _in_features(x: float, z: float, margin := 0.0) -> bool:
	if _plaza_e(x, z) < 1.3 + margin:
		return true
	for a in ALLEYS:
		if (x - path_x(z)) * float(a["side"]) > 0.0 and absf(z - float(a["z"])) < ALLEY_HALF + 1.0 + margin:
			return true
	return false


func _build_street_furniture() -> void:
	var metal := _tri_mat("metal_plate", Color(0.55, 0.6, 0.6), 0.5, 0.6)
	var dark := _tri_mat("metal_plate", Color(0.3, 0.34, 0.32), 0.6, 0.4)
	var bulb := HD2DMaterials.glow(Color("ff9a3a"), 3.5)
	# lampadaires au sodium, alternés de part et d'autre
	var z := 14.0
	var s := 1.0
	while z < 62.0:
		var x := path_x(z) + s * (STREET_HALF + 0.55)
		if not _in_features(x, z, 1.0):
			var base := Vector3(x, 0.14, z)
			_box(base + Vector3(0, 1.5, 0), Vector3(0.1, 3.0, 0.1), metal)
			_box(base + Vector3(-s * 0.35, 3.0, 0), Vector3(0.7, 0.07, 0.07), metal)
			_box(base + Vector3(-s * 0.7, 2.93, 0), Vector3(0.22, 0.1, 0.22), bulb)
			if _lights_budget > 0:
				_lights_budget -= 1
				var l := OmniLight3D.new()
				l.light_color = Color("ff9a3c")
				l.omni_range = 11.0
				l.light_energy = 4.2
				l.light_volumetric_fog_energy = 1.6
				l.shadow_enabled = false
				l.position = base + Vector3(-s * 0.7, 2.7, 0)
				add_child(l)
				renderer.register_local_light(l, 4.2)
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = Vector3(0.2, 3.0, 0.2)
			cs.shape = bs
			cs.position = base + Vector3(0, 1.5, 0)
			_bodies.add_child(cs)
		s = -s
		z += 6.5
	# amas de déchets / mobilier : groupés par masses contre les façades, jamais au milieu de la rue
	for ci in 14:
		var zc := _rng.randf_range(12.0, 60.0)
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var cx := path_x(zc) + side * (STREET_HALF + SIDEWALK + 0.25)
		if _in_features(cx, zc, 1.5):
			continue
		for k in _rng.randi_range(3, 6):
			var p := Vector3(cx + side * _rng.randf_range(0.0, 0.6), 0.14, zc + _rng.randf_range(-1.4, 1.4))
			match _rng.randi_range(0, 4):
				0:
					_box(p + Vector3(0, 0.33, 0), Vector3(0.55, 0.66, 1.1), dark)           # benne
				1:
					var c := _box(p + Vector3(0, 0.2, 0), Vector3(0.4, 0.4, 0.4), metal)
					c.rotation.y = _rng.randf() * TAU
				2:
					var cm := CylinderMesh.new()
					cm.top_radius = 0.2
					cm.bottom_radius = 0.22
					cm.height = 0.62
					var mi := MeshInstance3D.new()
					mi.mesh = cm
					mi.material_override = dark
					mi.position = p + Vector3(0, 0.31, 0)
					add_child(mi)
				3:
					var sm := SphereMesh.new()
					sm.radius = 0.2
					sm.height = 0.3
					var bag := MeshInstance3D.new()
					bag.mesh = sm
					bag.material_override = _tri_mat("asphalt", Color(0.5, 0.52, 0.5), 0.5, 0.0)
					bag.position = p + Vector3(0, 0.15, 0)
					add_child(bag)
				_:
					var vend := HD2DMaterials.glow(Color("38e0d0"), 1.6)                       # distributeur : face émissive
					_box(p + Vector3(0, 0.55, 0), Vector3(0.5, 1.1, 0.6), dark)
					_box(p + Vector3(-side * 0.26, 0.6, 0), Vector3(0.02, 0.7, 0.45), vend)
	# bancs et plots sur la place
	for k in 6:
		var pc := Vector2(path_x(PLAZA_Z), PLAZA_Z)
		var a := k * TAU / 6.0 + 0.4
		var p := pc + Vector2(cos(a) * PLAZA_R.x * 0.78, sin(a) * PLAZA_R.y * 0.78)
		_box(Vector3(p.x, 0.5, p.y), Vector3(0.9, 0.08, 0.35), dark).rotation.y = a
		_box(Vector3(p.x, 0.25, p.y), Vector3(0.7, 0.4, 0.2), metal).rotation.y = a


func _build_cables() -> void:
	# câbles tendus en travers de la rue : seulement là où ils passent au-dessus de la hauteur libre (jamais dans le tube de visibilité)
	var cab := StandardMaterial3D.new()
	cab.albedo_color = Color(0.04, 0.045, 0.05)
	cab.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var z := 12.0
	while z < 62.0:
		z += _rng.randf_range(4.0, 8.0)
		var y := _rng.randf_range(7.0, 11.0)
		var half_w := STREET_HALF + SIDEWALK + 0.6
		var c := Vector2(path_x(z), z)
		if _in_features(c.x, c.y, 1.0) or director.clearance(c, Vector2(half_w, 0.3)) < y + 1.0:
			continue
		var a := Vector3(c.x - half_w, y, z)
		var b := Vector3(c.x + half_w, y - _rng.randf_range(0.0, 0.8), z)
		var prev := a
		for i in range(1, 9):
			var t := i / 8.0
			var p := a.lerp(b, t)
			p.y -= sin(t * PI) * 0.7                                   # affaissement
			var seg := p - prev
			var mi := _box((p + prev) * 0.5, Vector3(0.04, 0.04, seg.length()), cab)
			mi.look_at_from_position((p + prev) * 0.5, p, Vector3.UP)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			prev = p


# ---------------------------------------------------------------- personnage, caméra, atmosphère

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.set_script(load("res://scenes/sandbox/sandbox_player.gd"))
	player.floor_max_angle = deg_to_rad(52.0)
	player.floor_snap_length = 0.45
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.22
	cap.height = 0.7
	cs.shape = cap
	cs.position = Vector3(0, 0.36, 0)
	player.add_child(cs)
	var sp := HD2DSprite.new()
	sp.name = "Sprite"
	sp.foot_px = 2
	sp.setup(HD2DMaterials.load_texture("res://assets/characters/hero/sheet4x4_red.png", false), 4, 4)
	player.add_child(sp)
	var an := HD2DSpriteAnimator.new()
	an.name = "Animator"
	an.sprite = sp
	player.add_child(an)
	var sz := 58.0
	player.position = Vector3(path_x(sz), terrain.height_at(path_x(sz), sz) + 0.3, sz)
	add_child(player)
	var halo := OmniLight3D.new()
	halo.omni_range = 3.5
	halo.light_color = Color("ffd8a0")
	halo.position = Vector3(0, 1.0, 0.3)
	player.add_child(halo)
	renderer.register_local_light(halo, 0.9)


func _build_camera() -> void:
	cam = HD2DCamera.new()
	cam.name = "Camera"
	cam.profile = _camera_profile()
	cam.target = player
	cam.bounds = Rect2(path_x(36.0) - 14.0, 12.0, 28.0, 48.0)
	cam.zoom = 1.0
	cam.current = true
	add_child(cam)
	renderer.bind_camera(cam)
	renderer.apply_render()
	(player as Node).set("camera", cam)
	cam.set_meta("occlusion_managed", true)
	occlusion = HD2DOcclusionManager.new()
	occlusion.name = "OcclusionManager"
	occlusion.camera = cam
	occlusion.target = player
	add_child(occlusion)


func _build_atmosphere() -> void:
	# pluie : traînées qui suivent le personnage (zone autour de la caméra), rien d'autre dans le monde
	_rain = GPUParticles3D.new()
	_rain.name = "Rain"
	_rain.amount = 1500
	_rain.lifetime = 0.9
	_rain.preprocess = 1.0
	_rain.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(15, 0.1, 15)
	pm.direction = Vector3(0.12, -1, 0.08)
	pm.spread = 2.0
	pm.initial_velocity_min = 21.0
	pm.initial_velocity_max = 25.0
	pm.gravity = Vector3.ZERO
	pm.particle_flag_align_y = true
	_rain.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.01, 0.4)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.billboard_keep_scale = true
	qm.albedo_color = Color(0.7, 0.82, 0.88, 0.16)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	_rain.draw_pass_1 = q
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rain)
	# vapeur : bouches d'aération contre les façades, avec un volume de brume LOCAL (le brouillard global reste léger)
	var vents: Array[Vector3] = []
	for a in ALLEYS:
		var az: float = a["z"]
		vents.append(Vector3(path_x(az) + float(a["side"]) * 4.4, 0.14, az + 2.3))
	vents.append(Vector3(path_x(PLAZA_Z) + 4.0, 0.1, PLAZA_Z + 2.0))
	vents.append(Vector3(path_x(44.0) - 3.9, 0.14, 44.0))
	vents.append(Vector3(path_x(18.0) + 3.9, 0.14, 18.0))
	for v in vents:
		_steam(v)


func _steam(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = 18
	p.lifetime = 3.2
	p.preprocess = 3.2
	p.visibility_aabb = AABB(Vector3(-3, 0, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.12
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 14.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3(0.05, 0.1, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.3, Color(1, 1, 1, 0.4))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.4, 0.4)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color(0.72, 0.7, 0.66, 0.7)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	p.draw_pass_1 = q
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fv.size = Vector3(3.2, 4.0, 3.2)
	var fm := FogMaterial.new()
	fm.density = 0.28
	fm.albedo = Color("d8cfc0")
	fm.emission = Color(0.1, 0.095, 0.085)                       # sans émission, le volume paraît noir quand la lumière ambiante est faible
	fv.material = fm
	fv.position = pos + Vector3(0, 1.4, 0)
	add_child(fv)


func _process(delta: float) -> void:
	if _rain and player:
		_rain.position = player.position + Vector3(0, 12.0, 0)
	if Input.is_key_pressed(KEY_1):
		renderer.set_lighting_preset("cyber_day")
	if Input.is_key_pressed(KEY_2):
		renderer.set_lighting_preset("cyber_dusk")
	if Input.is_key_pressed(KEY_3):
		renderer.set_lighting_preset("cyber_night")
	if Input.is_key_pressed(KEY_PAGEUP) or Input.is_key_pressed(KEY_EQUAL):
		cam.zoom_by(1.0 + delta)
	if Input.is_key_pressed(KEY_PAGEDOWN) or Input.is_key_pressed(KEY_MINUS):
		cam.zoom_by(1.0 - delta)


# ---------------------------------------------------------------- diagnostics

func _run_diagnostics() -> void:
	var n := int(_arg("--perf=", "0"))
	if n > 0:
		await _measure_perf(n)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--validate"):
		await _validate()
		get_tree().quit()


func _measure_perf(frames: int) -> void:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	for i in 90:
		await get_tree().process_frame
	var gpu := 0.0
	var worst := 0.0
	var fps := 0.0
	for i in frames:
		await get_tree().process_frame
		var g := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		gpu += g
		worst = maxf(worst, g)
		fps += Engine.get_frames_per_second()
	print("PERF gpu_ms=%.2f gpu_worst_ms=%.2f fps=%.0f draw_calls=%d objects=%d buildings=%d" % [gpu / frames, worst, fps / frames,
			int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
			int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)), _buildings.size()])


# ---------------------------------------------------------------- validation automatique de la composition
# Scènes de référence : positions, ambiances et graines FIXES, pour comparer les itérations. Une exécution = une graine ;
# tools/validate_city.py enchaîne plusieurs graines et agrège (voir docs/VALIDATION.md).

const VALIDATION_SCENES := [
	{"name": "entree", "light": "cyber_night", "z": 57.0, "dx": 0.0},
	{"name": "rue", "light": "cyber_dusk", "z": 44.0, "dx": 0.0},
	{"name": "place", "light": "cyber_night", "z": 34.0, "dx": 0.0},
	{"name": "ruelle", "light": "cyber_night", "z": 50.0, "dx": 3.5},
	{"name": "fond", "light": "cyber_day", "z": 22.0, "dx": 0.0},
]


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _grab() -> Image:
	return get_viewport().get_texture().get_image()


func _validate() -> void:
	var tag := "seed%d_%s" % [seed_value, "dir" if director.enabled else "nodir"]
	var dir_abs := ProjectSettings.globalize_path("res://captures/val")
	DirAccess.make_dir_recursive_absolute(dir_abs)
	var scenes: Array = []
	for sc in VALIDATION_SCENES:
		scenes.append(await _validate_scene(sc, tag, dir_abs))
	var geo := _scene_metrics()
	var out := {"seed": seed_value, "director": director.enabled, "scene": geo, "shots": scenes}
	var f := FileAccess.open(dir_abs + "/%s.json" % tag, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	print("VALIDATION_DONE ", tag)


func _validate_scene(sc: Dictionary, tag: String, dir_abs: String) -> Dictionary:
	renderer.set_lighting_preset(String(sc["light"]))
	var z := float(sc["z"])
	var x := path_x(z) + float(sc["dx"])
	player.position = Vector3(x, terrain.height_at(x, z) + 0.3, z)
	player.velocity = Vector3.ZERO
	_rain.emitting = true
	await _frames(70)
	cam._update(0.0, true)
	await _frames(20)
	var img := _grab()
	img.save_png(dir_abs + "/%s_%s.png" % [tag, sc["name"]])
	var m := HD2DCompositionValidator.image_metrics(img)
	m["hero_visibility"] = await _hero_visibility()
	var pm := _path_metrics(img)
	m.merge(pm)
	# stabilité temporelle : scène immobile, pluie coupée (la pluie bouge par nature)
	_rain.emitting = false
	await _frames(90)
	m["flicker"] = await _flicker(14)
	m["gpu_ms"] = await _gpu_ms(80)
	m["name"] = sc["name"]
	m["judge"] = HD2DCompositionValidator.judge(m)
	return m


func _count_marker(img: Image, center: Vector2i) -> int:
	var count := 0
	var data := img.get_data()
	var w := img.get_width()
	for y in range(maxi(center.y - 120, 0), mini(center.y + 120, img.get_height()), 1):
		for x in range(maxi(center.x - 120, 0), mini(center.x + 120, w), 1):
			var i := (y * w + x) * 4 if img.get_format() == Image.FORMAT_RGBA8 else (y * w + x) * 3
			if data[i] > 170 and data[i + 2] > 170 and data[i + 1] < 110:
				count += 1
	return count


func _hero_visibility() -> float:
	var sprite := player.get_node("Sprite") as Node3D
	sprite.visible = false
	var marker := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.7, 1.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1, 0, 1, 1)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.disable_fog = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	marker.mesh = q
	marker.material_override = mat
	marker.position = Vector3(0, 0.55, 0)
	player.add_child(marker)
	var center := Vector2i(cam.unproject_position(player.global_position + Vector3(0, 0.55, 0)))
	await _frames(4)
	var visible_px := _count_marker(_grab(), center)
	mat.no_depth_test = true
	await _frames(4)
	var total_px := _count_marker(_grab(), center)
	marker.queue_free()
	sprite.visible = true
	return minf(float(visible_px) / maxf(total_px, 1.0), 1.0)


func _path_metrics(img: Image) -> Dictionary:
	var g := HD2DCompositionValidator.luminance_grid(img)
	var lum: PackedFloat32Array = g["lum"]
	var gw: int = g["w"]
	var gh: int = g["h"]
	var vs := get_viewport().get_visible_rect().size
	var k := float(gw) / vs.x
	var space := cam.get_world_3d().direct_space_state
	var right := cam.ground_right()
	var n := 0
	var seen := 0
	var contrast := 0.0
	var contrast_n := 0
	for i in 14:
		var zz := player.position.z - 1.0 - i
		var p := Vector3(path_x(zz), terrain.height_at(path_x(zz), zz) + 0.15, zz)
		if cam.is_position_behind(p):
			continue
		var sp := cam.unproject_position(p)
		if sp.x < 0 or sp.y < 0 or sp.x >= vs.x or sp.y >= vs.y:
			continue
		n += 1
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(cam.global_position, p, 8))
		if not hit.is_empty():
			continue
		seen += 1
		var l_path := _lum_at(lum, gw, gh, sp * k)
		var l_a := _lum_at(lum, gw, gh, cam.unproject_position(p + right * 2.6) * k)
		var l_b := _lum_at(lum, gw, gh, cam.unproject_position(p - right * 2.6) * k)
		contrast += absf(l_path - (l_a + l_b) * 0.5)
		contrast_n += 1
	return {"path_visible": float(seen) / maxi(n, 1), "path_contrast": contrast / maxi(contrast_n, 1), "path_points": n}


func _lum_at(lum: PackedFloat32Array, w: int, h: int, p: Vector2) -> float:
	var s := 0.0
	var c := 0
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var x := clampi(int(p.x) + dx, 0, w - 1)
			var y := clampi(int(p.y) + dy, 0, h - 1)
			s += lum[y * w + x]
			c += 1
	return s / c


func _flicker(frames: int) -> float:
	var prev: PackedByteArray
	var sum := 0.0
	var n := 0
	for i in frames:
		await _frames(1)
		var im := _grab()
		im.resize(480, 270, Image.INTERPOLATE_NEAREST)
		im.convert(Image.FORMAT_L8)
		var d := im.get_data()
		if not prev.is_empty():
			var tot := 0
			for j in range(0, d.size(), 3):
				tot += absi(int(d[j]) - int(prev[j]))
			sum += float(tot) / (d.size() / 3.0)
			n += 1
		prev = d
	return sum / maxi(n, 1)


func _gpu_ms(frames: int) -> float:
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	await _frames(20)
	var s := 0.0
	for i in frames:
		await get_tree().process_frame
		s += RenderingServer.viewport_get_measured_render_time_gpu(rid)
	return s / frames


func _scene_metrics() -> Dictionary:
	var pts := PackedVector2Array()
	var rects: Array = []
	var heights: Array = []
	var region := Rect2(path_x(36.0) - 16.0, 10.0, 32.0, 52.0)
	for b in _buildings:
		var c: Vector2 = b["center"]
		var h: Vector2 = b["half"]
		rects.append(Rect2(c - h, h * 2.0))
		if region.has_point(c):
			pts.append(c)
			heights.append(float(b["height"]))
	var mean_h := 0.0
	for v in heights:
		mean_h += float(v)
	mean_h /= maxi(heights.size(), 1)
	var sd := 0.0
	for v in heights:
		sd += pow(float(v) - mean_h, 2.0)
	sd = sqrt(sd / maxi(heights.size(), 1))
	var skip := func(x: float, z: float) -> bool: return _kind_at(x, z) == 0 or _kind_at(x, z) == 1
	return {"buildings": _buildings.size(), "clark_evans": HD2DCompositionValidator.clark_evans(pts, region.get_area()), "mass_coherence": HD2DCompositionValidator.moran(pts, heights),
			"open_ratio": HD2DCompositionValidator.open_ratio(rects, region, skip, 1.0), "height_mean": mean_h, "height_sd": sd,
			"occlusion_rate": director.occlusion_rate(_boxes, 0.15)}
