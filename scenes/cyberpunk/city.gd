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
var gen: CyberGen
var _ground_mat: ShaderMaterial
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
	gen = CyberGen.new()
	gen.setup(self, director, seed_value, _arg("--mass=", "district"))
	gen.generate(self, _bodies, _occ_bodies, renderer)
	_paint_maps()
	_buildings = gen.buildings
	_boxes = gen.boxes()
	print("iter7 ", gen.stats)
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


func plaza_e(x: float, z: float) -> float:
	var c := path_x(PLAZA_Z)
	return pow((x - c) / PLAZA_R.x, 2.0) + pow((z - PLAZA_Z) / PLAZA_R.y, 2.0)


func _kind_at(x: float, z: float) -> int:
	var px := path_x(z)
	var d := absf(x - px)
	var e := plaza_e(x, z)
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
	_ground_mat = top
	_set_default_maps()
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
			if plaza_e(p.x, p.y) < 1.0:
				pts.append(p)
	for a in ALLEYS:
		var az: float = a["z"]
		for k in 6:
			pts.append(Vector2(path_x(az) + float(a["side"]) * (3.0 + k * 2.0), az))
	director.set_navigable(pts)


func _camera_profile() -> HD2DCameraProfile:
	var p := HD2DCameraProfile.new()
	var cfg := _arg("--camera=", "34,30,24,26").split(",")          # pitch, yaw, distance, fov (étude de configuration caméra)
	p.pitch_deg = float(cfg[0])
	p.yaw_deg = float(cfg[1])
	p.distance = float(cfg[2])
	p.fov = float(cfg[3])
	p.follow_speed = 6.0
	return p


func lot_blocked(center: Vector2, half: Vector2, row: int) -> bool:
	var px := path_x(center.y)
	var side := signf(center.x - px)
	for a in ALLEYS:
		if side == float(a["side"]) and absf(center.y - float(a["z"])) < half.y + ALLEY_HALF + 1.2:
			return true
	if row == 0:
		for ix in [-1.0, 0.0, 1.0]:
			for iz in [-1.0, 0.0, 1.0]:
				if plaza_e(center.x + half.x * ix, center.y + half.y * iz) < 1.18:
					return true
	return false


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
	var hv := await _hero_visibility(img)
	m["hero_visibility"] = hv["visibility"]
	m["hero_contrast"] = hv["contrast"]
	m["hero_rgb_contrast"] = hv["rgb_contrast"]
	m["hero_luma"] = hv["luma"]
	m["hero_legible"] = hv["legible"]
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


## Visibilité géométrique (part du personnage non masquée) ET lisibilité perceptive : un personnage non masqué mais noyé dans l'obscurité
## ou dans la même luminance que son fond ne compte pas comme pleinement visible. legible = visibilité x min(1, contraste / 0.05),
## contraste = |luminance du personnage - luminance de l'anneau de fond| (valeurs d'image 0..1) ; `img` : capture normale de la scène.
func _hero_visibility(img: Image) -> Dictionary:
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
	marker.visible = false
	await _frames(3)
	var bg := _grab()
	marker.visible = true
	await _frames(4)
	var visible_px := _count_marker(_grab(), center)
	mat.no_depth_test = true
	await _frames(4)
	var gm := _grab()
	var total_px := _count_marker(gm, center)
	marker.queue_free()
	sprite.visible = true
	var vis := minf(float(visible_px) / maxf(total_px, 1.0), 1.0)
	# pixels réels du personnage = différence entre la capture avec lui (`img`) et la capture sans lui (`bg`, prise sprite caché, sans marqueur)
	var w := gm.get_width()
	var h := gm.get_height()
	var x0 := maxi(center.x - 90, 8)
	var x1 := mini(center.x + 90, w - 8)
	var y0 := maxi(center.y - 110, 8)
	var y1 := mini(center.y + 110, h - 8)
	var mask := {}
	for y in range(y0, y1):
		for x in range(x0, x1):
			var d1 := img.get_pixel(x, y)
			var d2 := bg.get_pixel(x, y)
			if absf(d1.r - d2.r) + absf(d1.g - d2.g) + absf(d1.b - d2.b) > 0.25:
				mask[Vector2i(x, y)] = true
	var lh := 0.0
	var nh := 0
	var lr := 0.0
	var nr := 0
	var ch := Vector3.ZERO
	var cr := Vector3.ZERO
	var ring := {}
	for k in mask:
		var mp: Vector2i = k
		var pc := img.get_pixelv(mp)
		lh += pc.get_luminance()
		ch += Vector3(pc.r, pc.g, pc.b)
		nh += 1
		for dx in range(-7, 8, 7):
			for dy in range(-7, 8, 7):
				var n := Vector2i(mp.x + dx, mp.y + dy)
				if not mask.has(n) and not ring.has(n) and n.x >= 0 and n.y >= 0 and n.x < w and n.y < h:
					ring[n] = true
	for k in ring:
		var pr := bg.get_pixelv(k)
		lr += pr.get_luminance()
		cr += Vector3(pr.r, pr.g, pr.b)
		nr += 1
	var l_h := lh / maxf(nh, 1.0)
	var l_r := lr / maxf(nr, 1.0)
	var contrast := absf(l_h - l_r)
	var rgb_dist := (ch / maxf(nh, 1.0)).distance_to(cr / maxf(nr, 1.0)) / sqrt(3.0)      # distance couleur moyenne personnage / fond, 0..1
	# le personnage est une silhouette saturée : la lisibilité retient le meilleur des deux contrastes (luminance 0,05 ; couleur 0,10)
	var leg := minf(maxf(contrast / 0.05, rgb_dist / 0.10), 1.0)
	return {"visibility": vis, "contrast": contrast, "rgb_contrast": rgb_dist, "luma": l_h, "legible": vis * leg}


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
	var urban := _urban_metrics()
	return {"urban": urban, "buildings": _buildings.size(), "clark_evans": HD2DCompositionValidator.clark_evans(pts, region.get_area()), "mass_coherence": HD2DCompositionValidator.moran(pts, heights),
			"open_ratio": HD2DCompositionValidator.open_ratio(rects, region, skip, 1.0), "height_mean": mean_h, "height_sd": sd,
			"occlusion_rate": director.occlusion_rate(_boxes, 0.15)}


# ---------------------------------------------------------------- cartes du sol (marquages, usure, rétention d'eau)

const MARK_PX := 16
const WET_PX := 4


func _set_default_maps() -> void:
	var m := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	m.set_pixel(0, 0, Color(0, 0, 0, 0))
	_ground_mat.set_shader_parameter("mark_map", ImageTexture.create_from_image(m))
	var w := Image.create(1, 1, false, Image.FORMAT_R8)
	w.set_pixel(0, 0, Color(0.1, 0, 0))
	_ground_mat.set_shader_parameter("wet_map", ImageTexture.create_from_image(w))


func _blob(img: Image, ppu: int, x: float, z: float, r: float, col: Color, strength: float, additive: bool) -> void:
	var x0 := maxi(int((x - r) * ppu), 0)
	var x1 := mini(int((x + r) * ppu), img.get_width() - 1)
	var y0 := maxi(int((z - r) * ppu), 0)
	var y1 := mini(int((z + r) * ppu), img.get_height() - 1)
	for iy in range(y0, y1 + 1):
		for ix in range(x0, x1 + 1):
			var d := Vector2((ix + 0.5) / ppu - x, (iy + 0.5) / ppu - z).length() / r
			if d >= 1.0:
				continue
			var k := (1.0 - d * d) * strength
			var c := img.get_pixel(ix, iy)
			if additive:
				img.set_pixel(ix, iy, Color(clampf(c.r + k, 0.0, 1.0), 0, 0))
			else:
				# peinture : le pixel garde la couleur dominante et cumule la couverture
				var a := clampf(maxf(c.a, k), 0.0, 1.0)
				img.set_pixel(ix, iy, Color(col.r, col.g, col.b, a))


func _paint_maps() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + 7
	var wet := Image.create(W * WET_PX, D * WET_PX, false, Image.FORMAT_R8)
	wet.fill(Color(0.1, 0, 0))
	var mark := Image.create(W * MARK_PX, D * MARK_PX, false, Image.FORMAT_RGBA8)
	mark.fill(Color(0, 0, 0, 0))
	# caniveaux : l'eau suit la bordure de chaussée ; cuvette de la place
	var z := 2.0
	while z < D - 2.0:
		for s in [-1.0, 1.0]:
			_blob(wet, WET_PX, path_x(z) + float(s) * (STREET_HALF - 0.45), z, 1.1, Color.WHITE, 0.55, true)
		z += 0.8
	var pc := Vector2(path_x(PLAZA_Z), PLAZA_Z)
	for ix in range(-4, 5):
		for iz in range(-3, 4):
			var q := pc + Vector2(ix * 1.8, iz * 1.4)
			if plaza_e(q.x, q.y) < 0.8:
				_blob(wet, WET_PX, q.x, q.y, 1.6, Color.WHITE, 0.28, true)
	for a in gen.anchors.of_kind(&"drain"):
		_blob(wet, WET_PX, a.pos.x, a.pos.z, 1.7, Color.WHITE, 0.7, true)
	# salissures au pied des murs, taches d'huile et pièces de béton réparé
	for a in gen.anchors.of_kind(&"wall_base"):
		if rng.randf() < 0.5:
			var p: Vector3 = a.pos + a.normal * rng.randf_range(0.2, 0.7)
			_blob(mark, MARK_PX, p.x, p.z, rng.randf_range(0.5, 1.1), Color(0.05, 0.05, 0.055), rng.randf_range(0.3, 0.6), false)
			_blob(wet, WET_PX, p.x, p.z, 1.0, Color.WHITE, 0.2, true)
	for k in 70:
		var zz := rng.randf_range(8.0, 64.0)
		var xx := path_x(zz) + rng.randf_range(-STREET_HALF, STREET_HALF)
		if rng.randf() < 0.6:
			_blob(mark, MARK_PX, xx, zz, rng.randf_range(0.25, 0.8), Color(0.03, 0.03, 0.04), rng.randf_range(0.35, 0.7), false)       # huile / pneus
		else:
			_blob(mark, MARK_PX, xx, zz, rng.randf_range(0.3, 0.6), Color(0.3, 0.3, 0.3), rng.randf_range(0.4, 0.8), false)                # réparation
	# passages piétons (deux) : bandes blanches usées
	for zc in [47.0, 28.0]:
		for k in range(-4, 5):
			var xx2 := path_x(zc) + k * 0.62
			for iy in range(int((zc - 0.8) * MARK_PX), int((zc + 0.8) * MARK_PX)):
				for ix in range(int((xx2 - 0.2) * MARK_PX), int((xx2 + 0.2) * MARK_PX)):
					if ix >= 0 and iy >= 0 and ix < mark.get_width() and iy < mark.get_height() and rng.randf() < 0.82:
						mark.set_pixel(ix, iy, Color(0.62, 0.62, 0.58, 0.85))
	# plaques d'égout
	for a in gen.anchors.of_kind(&"drain"):
		if a.has_tag(&"plaza"):
			_blob(mark, MARK_PX, a.pos.x, a.pos.z, 0.45, Color(0.07, 0.07, 0.08), 1.0, false)
	_ground_mat.set_shader_parameter("mark_map", ImageTexture.create_from_image(mark))
	_ground_mat.set_shader_parameter("wet_map", ImageTexture.create_from_image(wet))


# ---------------------------------------------------------------- métriques urbaines (itération 7)

func _urban_metrics() -> Dictionary:
	var ad := HD2DUrbanMetrics.architectural_diversity(gen.buildings)
	var rep := HD2DUrbanMetrics.repetition(gen.buildings, gen.placements)
	var hd := HD2DUrbanMetrics.human_height_density(gen.placements, director.nav)
	var fd := HD2DUrbanMetrics.functional_diversity(gen.placements)
	var sem := HD2DUrbanMetrics.semantic_coherence(gen.verify_result)
	var nvol := 0
	for b in gen.buildings:
		nvol += (b["volumes"] as Array).size()
	var sr := HD2DUrbanMetrics.scale_richness(nvol, gen.placements)
	# plans de profondeur : éléments (volumes et modules) visibles depuis plusieurs positions de référence
	var scores: Array[float] = []
	var counts: Dictionary = {"foreground": 0, "main": 0, "background": 0}
	for zr in [57.0, 44.0, 34.0, 22.0]:
		var hero := Vector2(path_x(zr), zr)
		var pts := PackedVector2Array()
		for b in gen.buildings:
			var c: Vector2 = b["center"]
			if bool(director.screen_coords(c, hero)["in_frame"]):
				pts.append(c)
		for pl in gen.placements:
			var p: Vector3 = pl["pos"]
			if bool(director.screen_coords(Vector2(p.x, p.z), hero)["in_frame"]):
				pts.append(Vector2(p.x, p.z))
		var dd := HD2DUrbanMetrics.depth_distribution(pts, func(q: Vector2) -> StringName: return director.depth_plane(q, hero))
		scores.append(float(dd["score"]))
		for k in counts:
			counts[k] = int(counts[k]) + int((dd["counts"] as Dictionary)[k])
	var depth_score := 0.0
	for v in scores:
		depth_score += v
	depth_score /= maxf(scores.size(), 1)
	var m := {"arch_diversity": ad["score"], "repetition": rep["score"], "human_density": hd["score"], "depth_balance": depth_score,
			"semantic_coherence": sem, "functional_diversity": fd["score"], "scale_richness": sr["score"],
			"detail": {"architecture": ad, "repetition": rep, "human": hd, "functional": fd, "scales": sr, "depth_counts": counts,
					"semantic_violations": (gen.verify_result["violations"] as Array).slice(0, 8), "stats": gen.stats}}
	m["judge"] = HD2DUrbanMetrics.judge(m)
	return m
