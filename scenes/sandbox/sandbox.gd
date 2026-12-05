extends Node3D
## Scène de référence « village au bord du chemin », composée à la main : premier plan (buissons, grand arbre qui cadre),
## plan intermédiaire (chemin, héros, chaumière, mare), arrière-plan (falaises étagées, forêt). La génération procédurale viendra après.

const W := 48
const D := 56
const BASE := 1.0
const HOUSE_SCALE := 0.72
const K_GRASS := 0
const K_DIRT := 1
const K_SAND := 2
const K_COBBLE := 3
const K_DRY := 4

var renderer: HD2DRenderer
var cam: HD2DCamera
var terrain: HD2DTerrain
var player: CharacterBody3D

var _rng := RandomNumberGenerator.new()
var _nz := FastNoiseLite.new()
var _heights := PackedFloat32Array()
var _kinds := PackedByteArray()
var _blocked: Array[Rect2] = []
var _sprites: Dictionary = {}                 # nom -> Array[Transform3D]
var _tree_pts: Array[Vector2] = []

const SPRITES := {
	"tree_0": {"sway": 0.025, "shadow": true}, "tree_1": {"sway": 0.025, "shadow": true}, "tree_2": {"sway": 0.025, "shadow": true}, "tree_3": {"sway": 0.025, "shadow": true},
	"pine_0": {"sway": 0.018, "shadow": true}, "pine_1": {"sway": 0.018, "shadow": true}, "pine_2": {"sway": 0.018, "shadow": true},
	"bush_0": {"sway": 0.03, "shadow": true}, "bush_1": {"sway": 0.03, "shadow": true}, "bush_2": {"sway": 0.03, "shadow": true},
	"fern_0": {"sway": 0.05, "shadow": false}, "fern_1": {"sway": 0.05, "shadow": false},
	"tall_0": {"sway": 0.12, "shadow": false}, "tall_1": {"sway": 0.12, "shadow": false},
	"flower_0": {"sway": 0.07, "shadow": false}, "flower_1": {"sway": 0.07, "shadow": false}, "flower_2": {"sway": 0.07, "shadow": false}, "flower_3": {"sway": 0.07, "shadow": false},
	"mushroom_0": {"sway": 0.0, "shadow": false},
}


func _ready() -> void:
	_rng.seed = 42
	_nz.seed = 5
	_nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_nz.frequency = 0.11
	_build_renderer()
	_compute_map()
	_build_terrain()
	_build_water()
	_build_architecture()
	_build_vegetation()
	_flush_sprites()
	_build_player()
	_build_camera()
	_build_particles()
	var dbg := HD2DDebugPanel.new()
	dbg.name = "Debug"
	add_child(dbg)
	dbg.setup(renderer, cam)
	for a in OS.get_cmdline_user_args():                  # --at=x,z : place le héros (captures, tests)
		if a.begins_with("--at="):
			var xz := a.substr(5).split(",")
			player.position = Vector3(float(xz[0]), terrain.height_at(float(xz[0]), float(xz[1])) + 0.3, float(xz[1]))
			cam._update(0.0, true)
	var capture := HD2DCapture.new()
	add_child(capture)
	capture.run_if_requested(func(h: float) -> void: renderer.use_cycle = true; renderer.set_hour(h))


func _build_renderer() -> void:
	renderer = HD2DRenderer.new()
	renderer.name = "Renderer"
	renderer.render_profile = HD2DRenderProfile.new()
	renderer.lighting_profile = HD2DLightingPresets.make("day")
	add_child(renderer)
	renderer.set_hour(11.0)


# ---------------------------------------------------------------- carte : hauteurs et matériaux

func _n(x: float, z: float, f: float, off := 0.0) -> float:
	return _nz.get_noise_2d(x * f / 0.11 + off, z * f / 0.11 + off) * 0.5 + 0.5


func path_x(z: float) -> float:
	var t := clampf((55.0 - z) / 34.0, 0.0, 1.0)
	return 24.0 + 4.5 * t + 2.6 * sin(t * 5.5) * (1.0 - 0.4 * t)


func _compute_map() -> void:
	_heights.resize(W * D)
	_kinds.resize(W * D)
	for z in D:
		for x in W:
			var h := BASE
			var b1 := 14 + roundi((_n(x, 0, 0.35) - 0.5) * 5.0)
			var b2 := 7 + roundi((_n(x, 40, 0.3) - 0.5) * 5.0)
			var l1 := 6 + roundi((_n(70, z, 0.3) - 0.5) * 5.0)
			var l2 := 2 + roundi((_n(90, z, 0.3) - 0.5) * 3.0)
			var r1 := W - 7 + roundi((_n(30, z, 0.3) - 0.5) * 5.0)
			var r2 := W - 3 + roundi((_n(50, z, 0.3) - 0.5) * 3.0)
			if z < b1 or x < l1 or x >= r1:
				h = 2.5
			if z < b2 or x < l2 or x >= r2:
				h = 4.0
			var kind := K_GRASS
			var cx := x + 0.5
			var cz := z + 0.5
			# mare au premier plan à gauche : berge de sable à 0,5, fond à 0
			var r := pow((cx - 13.0) / 5.0, 2) + pow((cz - 33.0) / 3.3, 2)
			if r < 0.5:
				h = 0.0
			elif r < 1.0:
				h = 0.5
				kind = K_SAND
			if kind == K_GRASS:
				var yard := Vector2(cx, cz).distance_to(Vector2(28.5, 20.0))
				if yard < 2.6 or (Vector2(cx, cz).distance_to(Vector2(16.5, 23.5)) < 2.2):
					kind = K_DIRT
				elif _n(cx, cz, 0.22, 11.0) > 0.7:
					kind = K_DIRT
				elif _n(cx, cz, 0.12, 31.0) > 0.66:
					kind = K_DRY
			if cz >= 21.0 and absf(cx - path_x(cz)) < 1.15 and h == BASE:
				kind = K_COBBLE
			if cz >= 19.4 and cz < 22.0 and absf(cx - 28.5) < 1.6 and h == BASE:
				kind = K_COBBLE
			_heights[z * W + x] = h
			_kinds[z * W + x] = kind


func kind_cell(x: int, z: int) -> int:
	return _kinds[clampi(z, 0, D - 1) * W + clampi(x, 0, W - 1)]


func _build_terrain() -> void:
	var img := Image.create(W, D, false, Image.FORMAT_R8)
	for z in D:
		for x in W:
			img.set_pixel(x, z, Color(_kinds[z * W + x] / 255.0, 0, 0))
	var kind_tex := ImageTexture.create_from_image(img)
	var top := ShaderMaterial.new()
	top.shader = load("res://addons/hd2d/shaders/terrain_splat.gdshader")
	top.set_shader_parameter("kind_map", kind_tex)
	top.set_shader_parameter("map_size", Vector2(W, D))
	var names := ["grass", "dirt", "sand", "cobble", "grass_dry"]
	for i in names.size():
		var dir := "res://assets/textures/%s/" % names[i]
		top.set_shader_parameter("alb%d" % i, HD2DMaterials.load_texture(dir + "albedo.png", true))
		top.set_shader_parameter("nrm%d" % i, HD2DMaterials.load_texture(dir + "normal.png", true))
	top.set_shader_parameter("uv_scale", Vector4(1.0 / HD2DMaterials.world_size("grass"), 1.0 / HD2DMaterials.world_size("dirt"),
			1.0 / HD2DMaterials.world_size("sand"), 1.0 / HD2DMaterials.world_size("cobble")))
	top.set_shader_parameter("uv_scale4", 1.0 / HD2DMaterials.world_size("grass_dry"))
	terrain = HD2DTerrain.new()
	terrain.name = "Terrain"
	terrain.material_for = func(key: String) -> Material:
		if key == "top":
			return top
		return HD2DMaterials.get_material(key.split(":")[1], {"vertex_color": true})
	var kinds := PackedStringArray()
	kinds.resize(W * D)
	for i in W * D:
		kinds[i] = ["grass", "dirt", "sand", "cobble", "grass"][_kinds[i]]
	terrain.setup(W, D, _heights, kinds)
	add_child(terrain)
	terrain.build()


func _build_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var plane := PlaneMesh.new()
	plane.size = Vector2(W, D)
	water.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/water.gdshader")
	water.material_override = mat
	water.position = Vector3(W / 2.0, 0.3, D / 2.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


# ---------------------------------------------------------------- architecture, rochers, lumières

func _place(node: Node3D, x: float, z: float, yaw := 0.0, y_extra := 0.0) -> Node3D:
	node.position = Vector3(x, terrain.height_at(x, z) + y_extra, z)
	node.rotation_degrees.y = yaw
	add_child(node)
	return node


func _house(id: String, roof: String, x: float, z: float, size: Vector2, yaw := 0.0) -> void:
	var mats := {
		"base": HD2DMaterials.get_material("cobble"),
		"walls": HD2DMaterials.get_material("plaster_timber"),
		"roof": HD2DMaterials.get_material(roof, {"cull_disabled": true}),
		"wood": HD2DMaterials.get_material("wood_planks"),
		"glow": HD2DMaterials.glow(Color("ffa84a"), 0.8),
	}
	var h := HD2DProps.spawn("res://assets/meshes/%s.glb" % id, mats)
	h.scale = Vector3.ONE * HOUSE_SCALE
	_place(h, x, z, yaw)
	HD2DProps.add_box_collision(h, Vector3(size.x, 2.6, size.y), Vector3(0, 1.3, 0))
	_blocked.append(Rect2(x - size.x * HOUSE_SCALE / 2 - 0.6, z - size.y * HOUSE_SCALE / 2 - 0.6, size.x * HOUSE_SCALE + 1.2, size.y * HOUSE_SCALE + 1.2))
	var l := OmniLight3D.new()
	l.omni_range = 4.5
	l.light_color = Color("ffb060")
	l.position = h.position + h.transform.basis * Vector3(0, 1.0, (size.y / 2 + 0.6) * HOUSE_SCALE)
	add_child(l)
	renderer.register_local_light(l, 2.0)


func _rock(i: int, x: float, z: float, s := 1.0) -> void:
	var r := HD2DProps.spawn("res://assets/meshes/rock_%d.glb" % i, {"rock": HD2DMaterials.get_material("cliff", {"triplanar": true})})
	r.scale = Vector3.ONE * s
	_place(r, x, z, _rng.randf_range(0, 360), -0.05)
	HD2DProps.add_cylinder_collision(r, 0.45 * s, 0.6 * s)
	_blocked.append(Rect2(x - 0.7 * s, z - 0.7 * s, 1.4 * s, 1.4 * s))


func _lantern(x: float, z: float) -> void:
	var l := HD2DProps.spawn("res://assets/meshes/lantern.glb", {"wood": HD2DMaterials.get_material("wood_planks"), "glow": HD2DMaterials.glow(Color("ffc070"), 1.0)})
	_place(l, x, z)
	var o := OmniLight3D.new()
	o.omni_range = 6.0
	o.light_color = Color("ffbc6a")
	o.shadow_enabled = false                          # la lanterne contient la lampe : ses propres plaques bloqueraient la lumière en carrés d'ombre
	o.position = Vector3(0, 1.75, 0)
	l.add_child(o)
	renderer.register_local_light(o, 2.6)
	_blocked.append(Rect2(x - 0.3, z - 0.3, 0.6, 0.6))


func _build_architecture() -> void:
	_house("house_a", "roof_teal", 28.5, 17.6, Vector2(4.4, 3.0))
	_house("house_b", "roof_terracotta", 16.5, 21.0, Vector2(3.4, 3.0), -10.0)
	for r in [[21.6, 20.6, 0.7, 0], [11.0, 28.4, 0.8, 1], [17.6, 30.6, 0.6, 2], [36.0, 27.0, 0.8, 3], [35.6, 19.6, 0.7, 1], [20.0, 15.5, 1.0, 2], [8.5, 19.0, 1.0, 0],
			[38.0, 36.0, 0.7, 3], [24.5, 12.5, 0.9, 1]]:
		_rock(r[3], r[0], r[1], r[2])
	_lantern(path_x(36.0) - 1.9, 36.0)
	_lantern(path_x(29.0) + 1.9, 29.0)
	_lantern(path_x(24.0) - 1.9, 24.0)
	# accessoires autour de la chaumière : tonneaux, caisse, clôture du jardin
	var wood := HD2DMaterials.get_material("wood_planks")
	var band := HD2DMaterials.get_material("cobble")
	for b in [["barrel", 31.3, 19.6, 15.0], ["barrel", 31.9, 20.3, 80.0], ["crate", 25.6, 19.5, 20.0], ["crate", 25.2, 20.4, -25.0]]:
		var o := HD2DProps.spawn("res://assets/meshes/%s.glb" % b[0], {"wood": wood, "base": band})
		_place(o, b[1], b[2], b[3])
		_blocked.append(Rect2(b[1] - .4, b[2] - .4, .8, .8))
	for f in [[22.4, 23.6, 0.0], [24.4, 23.6, 0.0], [29.2, 23.6, 0.0], [31.2, 23.6, 0.0], [33.2, 23.6, 0.0], [34.2, 22.4, 90.0], [34.2, 20.4, 90.0]]:
		var o := HD2DProps.spawn("res://assets/meshes/fence.glb", {"wood": wood})
		_place(o, f[0], f[1], f[2])
		_blocked.append(Rect2(f[0] - 1.0, f[1] - .3, 2.0, .6) if f[2] == 0.0 else Rect2(f[0] - .3, f[1] - 1.0, .6, 2.0))
	# cristaux émissifs au bord de la mare
	var cr := HD2DProps.spawn("res://assets/meshes/crystal_a.glb", {"crystal": HD2DMaterials.get_material("crystal", {"emission_energy": 3.0, "triplanar": true})})
	_place(cr, 18.6, 33.4, 30.0)
	var cl := OmniLight3D.new()
	cl.omni_range = 5.0
	cl.light_color = Color("8a70ff")
	cl.position = Vector3(0, 0.7, 0)
	cr.add_child(cl)
	renderer.register_local_light(cl, 2.8)
	_blocked.append(Rect2(18.0, 33.0, 1.2, 1.2))


# ---------------------------------------------------------------- végétation multicouche

func _free(x: float, z: float, margin := 0.0) -> bool:
	if x < 0.5 or z < 0.5 or x > W - 0.5 or z > D - 0.5:
		return false
	var h := terrain.height_at(x, z)
	if h < 0.9:
		return false
	var k := kind_cell(floori(x), floori(z))
	if k == K_COBBLE or k == K_SAND:
		return false
	for r in _blocked:
		if r.grow(margin).has_point(Vector2(x, z)):
			return false
	for dz in [-1, 0, 1]:                                             # reste à distance du chemin
		for dx in [-1, 0, 1]:
			if kind_cell(floori(x) + dx, floori(z) + dz) == K_COBBLE and margin > 0.0:
				return false
	return true


func _add(name: String, x: float, z: float, s := 1.0) -> void:
	if not _sprites.has(name):
		_sprites[name] = []
	_sprites[name].append(Transform3D(Basis().scaled(Vector3.ONE * s), Vector3(x, terrain.height_at(x, z) - 0.04, z)))


func _build_vegetation() -> void:
	# 1. grands arbres : forêt dense sur les terrasses, bosquets dans la plaine, deux arbres d'avant-plan qui cadrent
	var framing := [["tree_1", 35.2, 40.5, 1.25], ["tree_0", 10.6, 43.5, 1.2], ["tree_3", 5.5, 36.0, 1.0], ["pine_1", 40.5, 31.0, 1.1]]
	for f in framing:
		_add(f[0], f[1], f[2], f[3])
		_tree_pts.append(Vector2(f[1], f[2]))
		_blocked.append(Rect2(f[1] - 0.5, f[2] - 0.4, 1.0, 0.8))
	for i in 9000:
		var x := _rng.randf_range(0.8, W - 0.8)
		var z := _rng.randf_range(0.8, 45.0)
		var h := terrain.height_at(x, z)
		var density := 0.0
		if h >= 2.4:
			density = 0.95
		elif z < 22.0 and (x < 8.0 or x > 40.0):
			density = 0.8
		else:
			density = clampf((_n(x, z, 0.1, 3.0) - 0.3) * 2.4, 0.15, 0.85)
		if z > 22.0 and absf(x - path_x(z)) < 4.2:                  # couloir dégagé autour du chemin et du héros
			density = 0.0
		if Vector2(x, z).distance_to(Vector2(28.5, 21.0)) < 5.0 or Vector2(x, z).distance_to(Vector2(16.5, 24.0)) < 3.5:
			density = 0.0
		if _rng.randf() > density or not _free(x, z, 1.1):
			continue
		var ok := true
		for p in _tree_pts:
			if p.distance_squared_to(Vector2(x, z)) < 4.4:
				ok = false
				break
		if not ok:
			continue
		_tree_pts.append(Vector2(x, z))
		var s := _rng.randf_range(0.85, 1.22)
		if h >= 2.4 and _rng.randf() < 0.55:
			_add("pine_%d" % _rng.randi_range(0, 2), x, z, s)
		else:
			_add("tree_%d" % [0, 0, 1, 1, 2, 3][_rng.randi_range(0, 5)], x, z, s)
	# 2. buissons et fougères : au pied des arbres, sur les bords, au premier plan
	for p in _tree_pts:
		if _rng.randf() < 0.55:
			var a := _rng.randf_range(0.0, TAU)
			var bx := p.x + cos(a) * _rng.randf_range(0.9, 1.7)
			var bz := p.y + sin(a) * _rng.randf_range(0.7, 1.4)
			if _free(bx, bz, 0.3):
				_add("bush_%d" % _rng.randi_range(0, 2) if _rng.randf() < 0.6 else "fern_%d" % _rng.randi_range(0, 1), bx, bz, _rng.randf_range(0.85, 1.3))
	for b in [[16.0, 45.4], [18.6, 46.8], [31.0, 46.0], [33.4, 44.6], [21.0, 47.2], [8.0, 41.0], [37.5, 43.0], [14.0, 36.8], [11.0, 38.0], [36.5, 31.6]]:
		_add("bush_%d" % _rng.randi_range(0, 2), b[0], b[1], _rng.randf_range(1.1, 1.5))
	# 3. herbes hautes, fleurs et champignons par touffes organiques (bruit) ; touffes basses sur toute l'herbe
	for z in D:
		for x in W:
			var k := kind_cell(x, z)
			if (k != K_GRASS and k != K_DRY) or terrain.height_cell(x, z) < 0.9:
				continue
			var clump := _n(x, z, 0.35, 50.0)
			var tall := int(round(maxf(0.0, (clump - 0.5) * 7.0)))
			for i in tall:
				var px := x + _rng.randf()
				var pz := z + _rng.randf()
				if _free(px, pz, 0.2):
					_add("tall_%d" % _rng.randi_range(0, 1), px, pz, _rng.randf_range(0.8, 1.2))
			if _n(x, z, 0.3, 90.0) > 0.68 and _rng.randf() < 0.55:
				var fx := x + _rng.randf()
				var fz := z + _rng.randf()
				if _free(fx, fz, 0.2):
					_add("flower_%d" % (int(_n(x, z, 0.08, 9.0) * 4.0) % 4), fx, fz, _rng.randf_range(0.8, 1.15))
			if _rng.randf() < 0.012 and _free(x + 0.5, z + 0.5, 0.2):
				_add("mushroom_0", x + 0.5, z + 0.5, 1.0)


func _flush_sprites() -> void:
	for name in _sprites:
		var cfg: Dictionary = SPRITES[name]
		var tex := HD2DMaterials.load_texture("res://assets/sprites/veg/%s.png" % name, false)
		var sz := Vector2(tex.get_width(), tex.get_height()) / 32.0
		var mesh := QuadMesh.new()
		mesh.size = sz
		mesh.center_offset = Vector3(0, sz.y / 2.0, 0)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://addons/hd2d/shaders/foliage.gdshader")
		mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("sprite_h", sz.y)
		mat.set_shader_parameter("wind_strength", cfg["sway"])
		var list: Array = _sprites[name]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for j in list.size():
			mm.set_instance_transform(j, list[j])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Veg_" + name
		mmi.multimesh = mm
		mmi.layers = 2
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cfg["shadow"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


# ---------------------------------------------------------------- personnage, caméra, particules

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
	sp.setup(HD2DMaterials.load_texture("res://assets/characters/hero/sheet4x4.png", false), 4, 4)
	player.add_child(sp)
	var an := HD2DSpriteAnimator.new()
	an.name = "Animator"
	an.sprite = sp
	player.add_child(an)
	player.position = Vector3(path_x(38.0), 1.3, 38.0)
	add_child(player)
	var halo := OmniLight3D.new()
	halo.omni_range = 3.5
	halo.light_color = Color("ffd8a0")
	halo.position = Vector3(0, 1.0, 0.3)
	player.add_child(halo)
	renderer.register_local_light(halo, 1.0)


func _build_camera() -> void:
	cam = HD2DCamera.new()
	cam.name = "Camera"
	cam.profile = HD2DCameraProfile.new()
	cam.target = player
	cam.bounds = Rect2(15.0, 22.0, 20.0, 20.0)
	cam.current = true
	add_child(cam)
	renderer.bind_camera(cam)
	renderer.apply_render()
	(player as Node).set("camera", cam)


func _build_particles() -> void:
	var p := GPUParticles3D.new()
	p.name = "Motes"
	p.amount = 36
	p.lifetime = 8.0
	p.preprocess = 8.0
	p.visibility_aabb = AABB(Vector3(0, -2, 0), Vector3(W, 8, D))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(11, 1.2, 11)
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 0.04
	pm.initial_velocity_max = 0.18
	pm.direction = Vector3(0.3, 1.0, 0.2)
	pm.spread = 120.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 1.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.25, Color(1, 1, 1, 0.9))
	ramp.add_point(0.75, Color(1, 1, 1, 0.9))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color("ffe9a0")
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	p.draw_pass_1 = q
	p.position = Vector3(24, 1.6, 34)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_PAGEUP) or Input.is_key_pressed(KEY_EQUAL):
		cam.zoom_by(1.0 + delta)
	if Input.is_key_pressed(KEY_PAGEDOWN) or Input.is_key_pressed(KEY_MINUS):
		cam.zoom_by(1.0 - delta)
	if Input.is_key_pressed(KEY_T):
		renderer.set_hour(renderer.hour + delta * 2.0)
