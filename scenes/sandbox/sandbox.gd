extends Node3D
## Sandbox graphique HD-2D (phase 1) : terrain 30 x 30 à plusieurs niveaux, chemin, maisons, rochers, végétation, eau, personnage,
## lumières locales, brouillard, particules et cycle jour/nuit. Le niveau est décrit ici en code ; il sera extrait en données (biomes) en phase 4.

const W := 30
const D := 30
const NUM_TUFT_SETS := 4
const HOUSE_SCALE := 0.72

var renderer: HD2DRenderer
var cam: HD2DCamera
var terrain: HD2DTerrain
var player: CharacterBody3D
var _rng := RandomNumberGenerator.new()
var _blocked := {}                      # cellules occupées par des objets (pas de touffes d'herbe dessus)


func _ready() -> void:
	_rng.seed = 42
	_build_renderer()
	_build_terrain()
	_build_water()
	_build_props()
	_build_player()
	_build_camera()
	_build_particles()
	_build_debug()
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
	var rp := HD2DRenderProfile.new()
	renderer.render_profile = rp
	renderer.lighting_profile = HD2DLightingPresets.make("day")
	add_child(renderer)
	renderer.set_hour(11.0)


# ---------------------------------------------------------------- terrain

func _heights_and_kinds() -> Array:
	var h := PackedFloat32Array()
	var k := PackedStringArray()
	h.resize(W * D)
	k.resize(W * D)
	for z in D:
		for x in W:
			var hh := 1.0
			var kind := "grass"
			# plateau nord-est
			if x >= 18 and x <= 28 and z >= 2 and z <= 11:
				hh = 3.0
			# escalier : marches de 0,5
			elif x >= 15 and x <= 17 and z >= 6 and z <= 8:
				hh = 1.5 + 0.5 * (x - 15)
			# colline ouest, deux étages
			elif x >= 2 and x <= 9 and z >= 3 and z <= 9:
				hh = 2.0
			elif x >= 1 and x <= 10 and z >= 2 and z <= 10:
				hh = 1.5
			# mare au sud-ouest : berge à 0,5 puis fond à 0
			var dx := (x + 0.5 - 8.0) / 5.0
			var dz := (z + 0.5 - 22.0) / 3.6
			var r := dx * dx + dz * dz
			if r < 0.55:
				hh = 0.0
			elif r < 1.0:
				hh = 0.5
				kind = "sand"
			# chemin pavé
			if (x == 14 or x == 15) and z >= 9:
				kind = "cobble"
			if x >= 14 and x <= 17 and z >= 6 and z <= 8 and not (x == 14 and false):
				kind = "cobble"
			if x >= 18 and x <= 23 and z >= 6 and z <= 7:
				kind = "cobble"
			if (x == 14 or x == 15) and z >= 9 and hh != 1.0:
				hh = 1.0
			if kind == "grass":
				var n := _hash2(x, z)
				if n > 0.93:
					kind = "grass_flowers"
				if (x > 10 and x < 14 and z > 12 and z < 15) or (x == 13 and z > 14):
					kind = "dirt" if n > 0.35 else kind
			h[z * W + x] = hh
			k[z * W + x] = kind
	return [h, k]


func _hash2(x: int, z: int) -> float:
	return fposmod(sin(float(x) * 127.1 + float(z) * 311.7) * 43758.5453, 1.0)


func _build_terrain() -> void:
	var hk := _heights_and_kinds()
	terrain = HD2DTerrain.new()
	terrain.name = "Terrain"
	terrain.material_for = func(key: String) -> Material:
		var parts := key.split(":")
		var kind := parts[1]
		var opts := {"vertex_color": true}
		if kind == "grass_flowers" or kind == "grass_dry":
			pass
		return HD2DMaterials.get_material(kind, opts)
	terrain.setup(W, D, hk[0], hk[1])
	add_child(terrain)
	terrain.build()
	# touffes d'herbe et fleurs en MultiMesh (quatre planches de sprites)
	_scatter_tufts(hk[1])


func _scatter_tufts(kinds: PackedStringArray) -> void:
	var tex := HD2DMaterials.load_texture("res://assets/sprites/tufts.png", false)
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.55, 0.55)
	mesh.center_offset = Vector3(0, 0.275, 0)
	var sets: Array[Array] = []
	for i in NUM_TUFT_SETS:
		sets.append([])
	for z in D:
		for x in W:
			var kind := kinds[z * W + x]
			if not kind.begins_with("grass") or _blocked.has(Vector2i(x, z)):
				continue
			var count := 3 if kind == "grass_flowers" else 2
			for i in count:
				var set_i := 3 if (kind == "grass_flowers" and i == 0) else _rng.randi_range(0, 2)
				var p := Vector3(x + _rng.randf(), terrain.height_cell(x, z), z + _rng.randf())
				sets[set_i].append(Transform3D(Basis().scaled(Vector3.ONE * _rng.randf_range(0.8, 1.3)), p))
	for i in NUM_TUFT_SETS:
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS
		mat.alpha_scissor_threshold = 0.5
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		mat.billboard_keep_scale = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.uv1_scale = Vector3(1.0 / NUM_TUFT_SETS, 1, 1)
		mat.uv1_offset = Vector3(float(i) / NUM_TUFT_SETS, 0, 0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = sets[i].size()
		for j in sets[i].size():
			mm.set_instance_transform(j, sets[i][j])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Tufts%d" % i
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)


func _build_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "Water"
	var plane := PlaneMesh.new()
	plane.size = Vector2(W, D)
	water.mesh = plane
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/water.gdshader")
	water.material_override = mat
	water.position = Vector3(W / 2.0, 0.32, D / 2.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


# ---------------------------------------------------------------- props

func _place(node: Node3D, x: float, z: float, yaw := 0.0, y_extra := 0.0) -> Node3D:
	node.position = Vector3(x, terrain.height_at(x, z) + y_extra, z)
	node.rotation_degrees.y = yaw
	add_child(node)
	return node


func _block(x: float, z: float, hw: float, hd: float) -> void:
	for cz in range(floori(z - hd), ceili(z + hd)):
		for cx in range(floori(x - hw), ceili(x + hw)):
			_blocked[Vector2i(cx, cz)] = true


func _house(id: String, roof: String, x: float, z: float, size: Vector2, yaw := 0.0) -> void:
	var mats := {
		"base": HD2DMaterials.get_material("cobble"),
		"walls": HD2DMaterials.get_material("plaster_timber"),
		"roof": HD2DMaterials.get_material(roof, {"cull_disabled": true}),
		"wood": HD2DMaterials.get_material("wood_planks"),
		"glow": HD2DMaterials.glow(Color("ffa84a"), 0.8),
	}
	var h := HD2DProps.spawn("res://assets/meshes/%s.glb" % id, mats)
	h.scale = Vector3.ONE * HOUSE_SCALE                 # maisons à l'échelle d'un héros de 23 texels de haut
	_place(h, x, z, yaw)
	HD2DProps.add_box_collision(h, Vector3(size.x, 2.6, size.y), Vector3(0, 1.3, 0))
	_block(x, z, size.x * HOUSE_SCALE / 2 + 0.5, size.y * HOUSE_SCALE / 2 + 0.5)
	# lueur chaude devant la porte
	var l := OmniLight3D.new()
	l.omni_range = 5.0
	l.light_color = Color("ffb060")
	l.shadow_enabled = false
	l.position = h.position + h.transform.basis * Vector3(0, 1.0, (size.y / 2 + 0.6) * HOUSE_SCALE)
	add_child(l)
	renderer.register_local_light(l, 2.2)


func _tree(kind: String, i: int, x: float, z: float) -> void:
	var leaves := HD2DMaterials.get_material("leaves", {"triplanar": true, "tint": Color(1, 1, 1) if kind == "tree" else Color(0.62, 0.9, 0.85)})
	var mats := {"trunk": HD2DMaterials.get_material("bark", {"triplanar": true}), "leaves": leaves}
	var t := HD2DProps.spawn("res://assets/meshes/%s_%d.glb" % [kind, i], mats)
	var s := _rng.randf_range(0.62, 0.85)
	t.scale = Vector3.ONE * s
	_place(t, x, z, _rng.randf_range(0, 360))
	HD2DProps.add_cylinder_collision(t, 0.22, 1.6)
	_block(x, z, 1.0, 1.0)


func _rock(i: int, x: float, z: float, s := 1.0) -> void:
	var r := HD2DProps.spawn("res://assets/meshes/rock_%d.glb" % i, {"rock": HD2DMaterials.get_material("cliff", {"triplanar": true})})
	r.scale = Vector3.ONE * s
	_place(r, x, z, _rng.randf_range(0, 360), -0.08)
	HD2DProps.add_cylinder_collision(r, 0.45 * s, 0.6 * s)
	_block(x, z, 0.8, 0.8)


func _lantern(x: float, z: float) -> void:
	var l := HD2DProps.spawn("res://assets/meshes/lantern.glb", {"wood": HD2DMaterials.get_material("wood_planks"), "glow": HD2DMaterials.glow(Color("ffc070"), 1.0)})
	_place(l, x, z)
	var o := OmniLight3D.new()
	o.omni_range = 6.5
	o.light_color = Color("ffbc6a")
	o.shadow_enabled = true
	o.position = Vector3(0, 1.75, 0)
	l.add_child(o)
	renderer.register_local_light(o, 3.0)


func _build_props() -> void:
	_house("house_a", "roof_teal", 22.5, 4.4, Vector2(4.4, 3.0))
	_house("house_b", "roof_terracotta", 10.5, 14.2, Vector2(3.4, 3.0), -8.0)
	_house("house_c", "roof_terracotta", 5.8, 6.1, Vector2(5.4, 3.4), 6.0)
	_house("house_b", "roof_teal", 26.0, 8.6, Vector2(3.4, 3.0), -12.0)
	# arbres : lisière ouest, nord et sud-est
	var spots := [
		[1.5, 14.0], [2.5, 17.5], [3.2, 12.0], [1.5, 26.0], [4.0, 28.0], [23.0, 27.5],
		[26.0, 22.0], [27.5, 18.0], [24.5, 16.0], [28.0, 27.5], [10.0, 10.5], [12.5, 6.0], [12.0, 2.5], [8.0, 1.5],
		[15.0, 2.0], [19.5, 1.5], [26.5, 1.5], [3.5, 1.5], [28.5, 13.0], [1.5, 20.0],
	]
	for i in spots.size():
		var sp: Array = spots[i]
		if sp[0] >= 18.0 and sp[1] <= 11.0 or sp[1] < 3.5:
			_tree("pine", i % 3, sp[0], sp[1])
		else:
			_tree("tree", i % 4, sp[0], sp[1])
	for r in [[3.2, 19.6, 1.2], [13.2, 21.4, 0.9], [12.4, 23.8, 1.1], [3.4, 24.8, 0.8], [17.5, 12.0, 1.0], [16.2, 10.4, 0.8], [27.2, 11.5, 1.1], [21.5, 11.6, 1.0],
			[9.4, 11.6, 1.0], [11.0, 9.8, 0.7], [20.0, 20.0, 1.2]]:
		_rock(_rng.randi_range(0, 3), r[0], r[1], r[2])
	for pos in [[13.1, 26.0], [16.9, 26.0], [13.1, 19.0], [16.9, 19.0], [13.1, 12.0], [16.9, 12.0], [19.4, 8.6]]:
		_lantern(pos[0], pos[1])
	# cristaux émissifs au bord de la mare
	var cr := HD2DProps.spawn("res://assets/meshes/crystal_a.glb", {"crystal": HD2DMaterials.get_material("crystal", {"emission_energy": 3.5, "triplanar": true})})
	_place(cr, 12.2, 20.4, 30.0)
	var cl := OmniLight3D.new()
	cl.omni_range = 5.5
	cl.light_color = Color("8a70ff")
	cl.position = Vector3(0, 0.7, 0)
	cr.add_child(cl)
	renderer.register_local_light(cl, 3.2)
	var cl_day := OmniLight3D.new()
	cl_day.omni_range = 2.5
	cl_day.light_color = Color("8a70ff")
	cl_day.light_energy = 0.8
	cl_day.position = Vector3(0, 0.7, 0)
	cr.add_child(cl_day)
	_block(12.2, 20.4, 1.0, 1.0)
	# brume localisée au-dessus de la mare
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	fv.size = Vector3(12, 1.6, 8)
	fv.position = Vector3(8, 1.0, 22)
	var fm := FogMaterial.new()
	fm.density = 0.9
	fm.albedo = Color("c8dcff")
	fm.height_falloff = 2.0
	fv.material = fm
	add_child(fv)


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
	player.position = Vector3(14.9, 1.2, 27.0)
	add_child(player)
	var halo := OmniLight3D.new()                 # petite lueur de la lanterne du héros : détache le personnage du décor
	halo.omni_range = 4.0
	halo.light_color = Color("ffd8a0")
	halo.position = Vector3(0, 1.0, 0.3)
	player.add_child(halo)
	renderer.register_local_light(halo, 1.3)


func _build_camera() -> void:
	cam = HD2DCamera.new()
	cam.name = "Camera"
	cam.profile = HD2DCameraProfile.new()
	cam.profile.distance = 18.0
	cam.target = player
	cam.bounds = Rect2(7.0, 7.0, 16.0, 16.0)
	cam.current = true
	add_child(cam)
	renderer.bind_camera(cam)
	renderer.apply_render()
	(player as Node).set("camera", cam)


func _build_particles() -> void:
	var p := GPUParticles3D.new()
	p.name = "Fireflies"
	p.amount = 140
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = AABB(Vector3(0, -2, 0), Vector3(30, 8, 30))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(15, 1.2, 15)
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.25
	pm.direction = Vector3(0.3, 1.0, 0.2)
	pm.spread = 120.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_noise_scale = 1.6
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.set_color(1, Color(1, 1, 1, 0))
	ramp.add_point(0.2, Color(1, 1, 1, 1))
	ramp.add_point(0.8, Color(1, 1, 1, 1))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.07, 0.07)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color("ffe9a0")
	qm.emission_enabled = true
	qm.emission = Color("ffe08a")
	qm.emission_energy_multiplier = 3.0
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	p.draw_pass_1 = q
	p.position = Vector3(15, 1.6, 15)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


func _build_debug() -> void:
	var dbg := HD2DDebugPanel.new()
	dbg.name = "Debug"
	add_child(dbg)
	dbg.setup(renderer, cam)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_PAGEUP) or Input.is_key_pressed(KEY_EQUAL):
		cam.zoom_by(1.0 + delta)
	if Input.is_key_pressed(KEY_PAGEDOWN) or Input.is_key_pressed(KEY_MINUS):
		cam.zoom_by(1.0 - delta)
	if Input.is_key_pressed(KEY_T):                   # avance le temps
		renderer.set_hour(renderer.hour + delta * 2.0)
