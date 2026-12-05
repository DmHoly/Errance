extends Node3D
## Atelier d'art : UNE ruelle cyberpunk de 20 m, composée à la main (Kowloon / Blade Runner), indépendante du générateur de ville.
## Tout est modélisé en MÈTRES puis converti en unités moteur (1 u = 2,4 m, le personnage mesure 0,7 u = 1,7 m).
## Arguments (après --) : --comp=A|B|C  --mood=neutral|atmo  --out=chemin.png
## Axes : la ruelle court le long de +Z (entrée z=0, fond z=20), murs à x = -1,8 (ouest) et x = +1,8 (est).

const K := 1.0 / 2.4
const W := 1.8
const LEN := 20.0

var batch := HD2DMeshBatch.new()
var rng := RandomNumberGenerator.new()
var renderer: HD2DRenderer
var cam: Camera3D
var hero: Node3D
var comp := "A"
var mood := "neutral"
var out_path := ""
var _neon_cache: Dictionary = {}
var _lights: Array[Dictionary] = []

# segments de façade : z0, z1, hauteur, saillie (+ = recul du mur), surplomb des étages hauts, variante de façade, palette, rez-de-chaussée
const WEST := [
	{"z0": -2.0, "z1": 4.2, "h": 17.0, "off": 0.0, "ov": 0.0, "var": 4, "pal": 2, "gf": "shop"},
	{"z0": 4.2, "z1": 8.8, "h": 25.0, "off": 0.45, "ov": 0.9, "var": 0, "pal": 0, "gf": "shutter"},
	{"z0": 8.8, "z1": 12.6, "h": 14.0, "off": -0.25, "ov": 0.0, "var": 3, "pal": 1, "gf": "noodle"},
	{"z0": 12.6, "z1": 17.4, "h": 27.0, "off": 0.55, "ov": 1.0, "var": 4, "pal": 0, "gf": "door"},
	{"z0": 17.4, "z1": 24.0, "h": 20.0, "off": 0.0, "ov": 0.0, "var": 0, "pal": 3, "gf": "shop"},
]
const EAST := [
	{"z0": -2.0, "z1": 3.4, "h": 22.0, "off": 0.3, "ov": 0.7, "var": 0, "pal": 0, "gf": "door"},
	{"z0": 3.4, "z1": 8.2, "h": 15.0, "off": 0.0, "ov": 0.0, "var": 4, "pal": 2, "gf": "repair"},
	{"z0": 8.2, "z1": 12.8, "h": 24.0, "off": 0.65, "ov": 1.1, "var": 3, "pal": 1, "gf": "shutter"},
	{"z0": 12.8, "z1": 16.2, "h": 18.0, "off": -0.15, "ov": 0.0, "var": 4, "pal": 0, "gf": "shop"},
	{"z0": 16.2, "z1": 24.0, "h": 29.0, "off": 0.4, "ov": 0.8, "var": 0, "pal": 3, "gf": "door"},
]
const OVER_Y := 9.5          # au-dessus, les étages surplombent la ruelle

const RED := Color(1.0, 0.27, 0.22)
const SODIUM := Color(1.0, 0.6, 0.16)
const TURQ := Color(0.27, 1.0, 0.89)
const ACID := Color(0.69, 1.0, 0.27)
const WARM := Color(1.0, 0.8, 0.52)
const CONC := Color(0.62, 0.62, 0.6)
const DARK := Color(0.2, 0.21, 0.22)
const METAL := Color(0.5, 0.52, 0.52)
const RUST := Color(0.5, 0.28, 0.16)


func _arg(prefix: String, fallback: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return fallback


func _ready() -> void:
	comp = _arg("--comp=", "A")
	mood = _arg("--mood=", "neutral")
	out_path = _arg("--out=", "")
	rng.seed = 1971
	HD2DOcclusionManager.ensure_globals()
	_build_renderer()
	_build_world()
	_build_hero()
	_build_camera()
	_apply_mood()
	if out_path != "":
		_capture_and_quit()


# ---------------------------------------------------------------- utilitaires (mètres -> unités)

func seg_at(side: float, z: float) -> Dictionary:
	var arr: Array = WEST if side < 0.0 else EAST
	for s in arr:
		if z >= float(s["z0"]) and z < float(s["z1"]):
			return s
	return arr[arr.size() - 1]


## Abscisse (signée) du nu de façade à l'altitude y, côté `side`.
func face_x(side: float, z: float, y: float) -> float:
	var s := seg_at(side, z)
	var d: float = W + float(s["off"])
	if y > OVER_Y:
		d -= float(s["ov"])
	return side * d


func box(c: Vector3, s: Vector3, col: Color, v := 10, basis := Basis.IDENTITY, seed_ := 0.0, bay := 1.0, pal := 0) -> void:
	batch.add_box(c * K, s * K, col, Color(seed_, (c.y + s.y * 0.5) * K, float(v + 16 * pal), bay), basis)


func cyl(c: Vector3, r: float, h: float, col: Color, v := 12, segs := 10) -> void:
	batch.add_cylinder(c * K, r * K, r * K, h * K, col, Color(0.0, (c.y + h * 0.5) * K, float(v), 1.0), segs)


## Segment épais (câble, tuyau) entre deux points, en boîte orientée.
func rod(a: Vector3, b: Vector3, thick: float, col: Color, v := 12) -> void:
	var d := b - a
	if d.length() < 0.001:
		return
	var up := Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT
	box((a + b) * 0.5, Vector3(thick, thick, d.length()), col, v, Basis.looking_at(d.normalized(), up))


func cable(a: Vector3, b: Vector3, sag: float, thick := 0.025, col := Color(0.03, 0.03, 0.035), n := 10) -> void:
	var prev := a
	for i in range(1, n + 1):
		var t := float(i) / n
		var p := a.lerp(b, t) - Vector3(0, sin(t * PI) * sag, 0)
		rod(prev, p, thick, col)
		prev = p


func light(p: Vector3, col: Color, energy: float, rng_m: float, fog := 1.0) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_m * K
	l.light_energy = energy
	l.light_volumetric_fog_energy = fog
	l.shadow_enabled = false
	l.position = p * K
	add_child(l)
	renderer.register_local_light(l, energy)


func neon(name: String) -> Dictionary:
	if _neon_cache.has(name):
		return _neon_cache[name]
	var tex := HD2DMaterials.load_texture("res://assets/sprites/signs/%s.png" % name, false)
	var img := tex.get_image()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/neon_sign.gdshader")
	mat.set_shader_parameter("sign_tex", tex)
	var best := Color.WHITE
	var bl := -1.0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.get_luminance() > bl:
				bl = c.get_luminance()
				best = c
	var e := {"mat": mat, "size": Vector2(img.get_width(), img.get_height()) / 32.0, "color": best}
	_neon_cache[name] = e
	return e


## Enseigne néon. `width_m` : largeur voulue en mètres ; orientation donnée par la base (z = normale du panneau).
func sign_at(name: String, p: Vector3, basis: Basis, width_m: float, flick := 0.0, lit := true, dbl := false) -> void:
	var e := neon(name)
	var sz: Vector2 = e["size"]
	var scale := width_m * K / sz.x
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = sz * scale
	mi.mesh = q
	var m := (e["mat"] as ShaderMaterial).duplicate() as ShaderMaterial
	m.set_shader_parameter("flicker", flick)
	m.set_shader_parameter("phase", rng.randf() * 50.0)
	mi.material_override = m
	mi.transform = Transform3D(basis, p * K)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	if dbl:
		var m2 := mi.duplicate() as MeshInstance3D
		m2.transform = Transform3D(basis * Basis(Vector3.UP, PI), p * K)
		add_child(m2)
	if lit:
		light(p + basis.z * 0.9, e["color"], 1.4, width_m * 1.4 + 1.5, 0.8)


func poster(p: Vector3, basis: Basis, idx: int, h_m := 1.5) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(h_m * 16.0 / 24.0, h_m) * K
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.albedo_texture = HD2DMaterials.load_texture("res://assets/sprites/urban/poster_%d.png" % (idx % 8), false)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	mi.material_override = m
	mi.transform = Transform3D(basis, p * K)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------------------------------------------------------------- rendu

func _build_renderer() -> void:
	renderer = HD2DRenderer.new()
	var rp := HD2DRenderProfile.new()
	rp.profile_name = "art_lab"
	rp.dof_enabled = false
	rp.ssao_radius = 1.2
	rp.ssao_intensity = 2.0
	rp.ssr_enabled = true
	rp.ssr_max_steps = 96
	rp.exposure = 1.0
	rp.contrast = 1.05
	rp.vignette = 0.0
	if mood == "neutral":
		rp.glow_enabled = false
		rp.fog_enabled = false
		rp.volumetric_fog_enabled = false
	else:
		rp.glow_enabled = true
		rp.glow_intensity = 0.8
		rp.glow_bloom = 0.05
		rp.glow_hdr_threshold = 0.95
		rp.fog_enabled = true
		rp.fog_density = 0.012
		rp.fog_aerial_perspective = 0.35
		rp.volumetric_fog_enabled = true
		rp.volumetric_fog_density = 0.02
		rp.volumetric_fog_anisotropy = 0.4
		rp.volumetric_fog_length = 40.0
		rp.vignette = 0.28
	renderer.render_profile = rp
	renderer.lighting_profile = HD2DLightingPresets.make("cyber_night")
	add_child(renderer)


func _apply_mood() -> void:
	var p := HD2DLightingPresets.make("cyber_night")
	if mood == "neutral":
		# éclairage neutre : grise lumière de ciel couvert, ombres douces, aucune teinte
		p.sun_color = Color(1, 1, 1)
		p.sun_energy = 1.05
		p.sun_elevation_deg = 62.0
		p.sun_azimuth_deg = 20.0
		p.shadow_opacity = 0.75
		p.ambient_color = Color(0.82, 0.84, 0.86)
		p.ambient_energy = 0.85
		p.local_lights = 0.35
		p.sky_top = Color(0.55, 0.57, 0.6)
		p.sky_horizon = Color(0.7, 0.7, 0.7)
		p.emission_boost = 0.8
	else:
		p.sun_energy = 0.28
		p.ambient_energy = 0.55
		p.ambient_color = Color("2c3c42")
		p.local_lights = 1.1
		p.emission_boost = 1.5
		p.volumetric_fog_energy = 1.1
	renderer.lighting_profile = p
	renderer.apply_lighting()


func _build_hero() -> void:
	var sp := HD2DSprite.new()
	sp.foot_px = 2
	sp.setup(HD2DMaterials.load_texture("res://assets/characters/hero/sheet4x4_red.png", false), 4, 4)
	hero = Node3D.new()
	hero.add_child(sp)
	hero.position = Vector3(0.1, 0.0, 12.5) * K
	add_child(hero)


func _build_camera() -> void:
	cam = Camera3D.new()
	cam.fov = 26.0
	cam.near = 0.5
	cam.far = 200.0
	add_child(cam)
	cam.make_current()
	var from := Vector3(0, 12, -14)
	var to := Vector3(0, 2, 12)
	match comp:
		"A":      # 3/4 haute, caméra de jeu : on plonge dans la ruelle depuis la rue
			from = Vector3(9.0, 15.0, -9.0)
			to = Vector3(-0.3, 2.2, 12.5)
			cam.fov = 28.0
		"B":      # plan moyen bas : le coin du bouiboui, le personnage à hauteur d'yeux
			from = Vector3(2.4, 2.6, 2.0)
			to = Vector3(-0.8, 1.7, 11.0)
			cam.fov = 38.0
		"C":      # contre-plongée vers le fond : étages surplombants, câbles, ciel en fente
			from = Vector3(-0.2, 1.4, 4.0)
			to = Vector3(0.3, 7.5, 19.0)
			cam.fov = 52.0
		"D":      # vue du dessus oblique côté est : escalier, balcons, passerelle
			from = Vector3(-8.0, 11.0, 6.0)
			to = Vector3(1.6, 5.0, 12.0)
			cam.fov = 30.0
	cam.position = from * K
	cam.look_at(to * K)
	RenderingServer.global_shader_parameter_set("hd2d_camera_pos", cam.position)
	RenderingServer.global_shader_parameter_set("hd2d_focus_pos", hero.position)


func _capture_and_quit() -> void:
	for i in 70:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_path)
	print("ART_LAB_SAVED ", out_path)
	get_tree().quit()


# ---------------------------------------------------------------- monde

func _build_world() -> void:
	_build_ground()
	for side in [-1.0, 1.0]:
		_build_wall(side)
	_build_end_of_alley()
	for side in [-1.0, 1.0]:
		_ground_floor(side)
		_upper_floors(side)
		_pipes(side)
	_east_stairs()
	_overhead()
	_street_props()
	var mi := MeshInstance3D.new()
	mi.mesh = batch.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/facade.gdshader")
	mat.set_shader_parameter("wall_tex", HD2DMaterials.load_texture("res://assets/textures/concrete/albedo.png", true))
	mat.set_shader_parameter("wall_nrm", HD2DMaterials.load_texture("res://assets/textures/concrete/normal.png", true))
	mat.set_shader_parameter("metal_tex", HD2DMaterials.load_texture("res://assets/textures/metal_plate/albedo.png", true))
	mat.set_shader_parameter("wall_scale", 1.0 / HD2DMaterials.world_size("concrete"))
	mat.set_shader_parameter("wetness", 0.45)
	mi.material_override = mat
	add_child(mi)


func _build_ground() -> void:
	# chaussée de la ruelle (béton/asphalte usé) + rue transversale à l'entrée et au fond
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40.0, 60.0) * K
	g.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_texture = HD2DMaterials.load_texture("res://assets/textures/asphalt/albedo.png", true)
	m.normal_enabled = true
	m.normal_texture = HD2DMaterials.load_texture("res://assets/textures/asphalt/normal.png", true)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	m.uv1_scale = Vector3(40.0, 60.0, 1.0) * K / HD2DMaterials.world_size("asphalt")
	m.albedo_color = Color(0.7, 0.7, 0.7)
	m.roughness = 0.42
	m.metallic_specular = 0.7
	g.material_override = m
	g.position = Vector3(0, 0, 10.0) * K
	add_child(g)
	# caniveau central : bande sombre en creux
	box(Vector3(0.0, 0.01, 10.0), Vector3(0.38, 0.03, 24.0), Color(0.07, 0.075, 0.08), 12)
	for z in range(0, 24):
		box(Vector3(0.0, 0.03, float(z) + 0.5), Vector3(0.4, 0.015, 0.06), Color(0.2, 0.2, 0.2), 12)
	# dalles de réparation, plaque d'égout, flaques (miroirs sombres, contours irréguliers)
	box(Vector3(-0.9, 0.012, 6.8), Vector3(1.1, 0.02, 1.3), Color(0.38, 0.38, 0.36), 10)
	box(Vector3(0.7, 0.012, 15.2), Vector3(1.4, 0.02, 0.9), Color(0.34, 0.34, 0.33), 10)
	cyl(Vector3(0.55, 0.018, 9.3), 0.42, 0.035, Color(0.15, 0.15, 0.16), 12, 14)
	for k in 6:
		box(Vector3(0.55, 0.036, 9.3), Vector3(0.62, 0.012, 0.04), Color(0.3, 0.3, 0.3), 12, Basis(Vector3.UP, k * PI / 6.0))
	var pud := StandardMaterial3D.new()
	pud.albedo_color = Color(0.015, 0.02, 0.025)
	pud.roughness = 0.03
	pud.metallic = 0.0
	pud.metallic_specular = 1.0
	var pb := HD2DMeshBatch.new()
	var spots := [Vector3(-0.6, 0, 3.4), Vector3(0.5, 0, 6.0), Vector3(-0.2, 0, 11.2), Vector3(0.9, 0, 13.6), Vector3(-0.7, 0, 16.0), Vector3(0.2, 0, 18.6), Vector3(-1.1, 0, 9.6)]
	for sp in spots:
		for k in 4:                                  # flaque = amas de rectangles tournés : bord en escalier, forme irrégulière
			pb.add_box(Vector3(sp.x + rng.randf_range(-0.3, 0.3), 0.022, sp.z + rng.randf_range(-0.6, 0.6)) * K,
					Vector3(rng.randf_range(0.5, 1.3), 0.004, rng.randf_range(0.4, 1.0)) * K, Color.WHITE, Color(), Basis(Vector3.UP, rng.randf() * 1.2))
	var pmi := MeshInstance3D.new()
	pmi.mesh = pb.commit()
	pmi.material_override = pud
	add_child(pmi)
	# trottoir de la rue transversale (hors ruelle)
	box(Vector3(0, -0.05, -6.0), Vector3(40, 0.1, 8.0), Color(0.5, 0.5, 0.48), 10)


func _build_wall(side: float) -> void:
	var arr: Array = WEST if side < 0.0 else EAST
	for i in arr.size():
		var s: Dictionary = arr[i]
		var z0: float = s["z0"]
		var z1: float = s["z1"]
		var fx := W + float(s["off"])
		var h: float = s["h"]
		var depth := 9.0
		var tint := Color(0.95, 0.93, 0.88) * rng.randf_range(0.82, 1.0)
		var sd := rng.randf_range(0.0, 8.0)
		var v: int = int(s["var"])
		var pal: int = int(s["pal"])
		var bay := 0.85 + 0.15 * float(i % 3)
		if float(s["ov"]) > 0.0:
			# socle jusqu'à OVER_Y, puis étages en surplomb (sur-épaisseur côté ruelle) : le ciel se réduit à une fente
			box(Vector3(side * (fx + depth * 0.5), OVER_Y * 0.5, (z0 + z1) * 0.5), Vector3(depth, OVER_Y, z1 - z0), tint, v, Basis.IDENTITY, sd, bay, pal)
			var fx2 := fx - float(s["ov"])
			box(Vector3(side * (fx2 + (depth + float(s["ov"])) * 0.5), OVER_Y + (h - OVER_Y) * 0.5, (z0 + z1) * 0.5), Vector3(depth + float(s["ov"]), h - OVER_Y, z1 - z0),
					tint * 0.92, (v + 1) % 5 if (v + 1) % 5 != 3 else 0, Basis.IDENTITY, sd + 3.0, bay * 1.1, pal)
			# corbeaux / poutrelles sous le surplomb
			for k in 5:
				var zz := z0 + (z1 - z0) * (float(k) + 0.5) / 5.0
				box(Vector3(side * (fx - float(s["ov"]) * 0.5), OVER_Y - 0.3, zz), Vector3(float(s["ov"]) + 0.1, 0.3, 0.22), DARK, 12)
				rod(Vector3(side * fx, OVER_Y - 1.4, zz), Vector3(side * (fx - float(s["ov"]) + 0.05), OVER_Y - 0.15, zz), 0.14, DARK)
		else:
			box(Vector3(side * (fx + depth * 0.5), h * 0.5, (z0 + z1) * 0.5), Vector3(depth, h, z1 - z0), tint, v, Basis.IDENTITY, sd, bay, pal)
		# couronnement : acrotère, citerne, caisson technique
		var topx := face_x(side, (z0 + z1) * 0.5, h)
		box(Vector3(topx + side * 0.2, h + 0.25, (z0 + z1) * 0.5), Vector3(0.5, 0.5, z1 - z0), CONC * 0.7, 10)
		if i % 2 == 0:
			cyl(Vector3(topx + side * 2.0, h + 1.2, z0 + 1.6), 0.9, 2.2, Color(0.55, 0.5, 0.44), 10, 12)
	# joint d'ombre / pied de mur : plinthe sombre et rigole humide
	box(Vector3(side * (W - 0.02), 0.2, 10.0), Vector3(0.12, 0.4, LEN + 6.0), Color(0.12, 0.12, 0.13), 12)


func _build_end_of_alley() -> void:
	# la ruelle débouche sur une rue éclairée au sodium : mur de fond lointain + tour + grande enseigne
	box(Vector3(0, 14.0, 31.0), Vector3(26.0, 28.0, 2.0), Color(0.3, 0.32, 0.34), 3, Basis.IDENTITY, 4.0, 1.0, 1)
	box(Vector3(-6.0, 24.0, 36.0), Vector3(6.0, 48.0, 5.0), Color(0.24, 0.26, 0.28), 5, Basis.IDENTITY, 9.0, 0.9, 1)
	box(Vector3(7.0, 20.0, 38.0), Vector3(8.0, 40.0, 5.0), Color(0.22, 0.24, 0.26), 0, Basis.IDENTITY, 2.0, 1.0, 0)
	box(Vector3(0.0, 0.5, 26.0), Vector3(30.0, 0.04, 8.0), Color(0.45, 0.4, 0.3), 11)        # la chaussée éclairée du fond
	light(Vector3(0, 4.0, 25.0), SODIUM, 3.0, 14.0, 1.4)
	sign_at("neon_h_3", Vector3(0.0, 11.0, 29.9), Basis.IDENTITY, 9.0, 0.1, true)
	sign_at("neon_v_2", Vector3(-4.6, 7.5, 29.9), Basis.IDENTITY, 2.4, 0.0, true)
	# silhouettes lointaines sur la rue du fond : deux passants, un vélo
	box(Vector3(-2.0, 0.9, 27.0), Vector3(0.45, 1.7, 0.3), Color(0.03, 0.03, 0.04), 12)
	box(Vector3(2.6, 0.9, 26.0), Vector3(0.45, 1.65, 0.3), Color(0.03, 0.03, 0.04), 12)


func _ground_floor(side: float) -> void:
	var arr: Array = WEST if side < 0.0 else EAST
	for s in arr:
		var z0: float = max(float(s["z0"]), 0.0)
		var z1: float = min(float(s["z1"]), LEN)
		if z1 - z0 < 1.0:
			continue
		var zc := (z0 + z1) * 0.5
		var fx := face_x(side, zc, 0.0)
		var n := Basis(Vector3(0, 0, side), Vector3.UP, Vector3(-side, 0, 0))   # normale -> vers la ruelle (z local = vers le centre)
		match String(s["gf"]):
			"shop":
				_shopfront(side, fx, z0 + 0.4, z1 - 0.4, n)
			"shutter":
				_shutter(side, fx, z0 + 0.3, z1 - 0.3)
			"noodle":
				_noodle_bar(side, fx, z0 + 0.3, z1 - 0.3, n)
			"repair":
				_repair_shop(side, fx, z0 + 0.4, z1 - 0.4, n)
			"door":
				_door_block(side, fx, z0, z1, n)


func _shopfront(side: float, fx: float, z0: float, z1: float, n: Basis) -> void:
	var zc := (z0 + z1) * 0.5
	var len := z1 - z0
	var c: Color = [TURQ, WARM, SODIUM, ACID][int(zc) % 4]
	var tx := fx - side * 0.1
	box(Vector3(tx, 1.35, zc), Vector3(0.2, 2.5, len + 0.3), DARK, 12)                                   # châssis
	box(Vector3(tx - side * 0.06, 1.4, zc), Vector3(0.06, 2.2, len - 0.15), c * 0.85, 11)                # vitrine éclairée
	for k in range(1, 4):                                                                                   # montants
		box(Vector3(tx - side * 0.09, 1.4, z0 + len * float(k) / 4.0), Vector3(0.08, 2.2, 0.07), DARK, 12)
	box(Vector3(tx - side * 0.2, 0.95, zc), Vector3(0.5, 0.1, len - 0.1), METAL, 10)                      # comptoir
	for k in 4:                                                                                             # marchandises : étagères
		box(Vector3(tx - side * 0.12, 0.6 + k * 0.5, zc), Vector3(0.18, 0.04, len - 0.4), DARK, 12)
		for j in 4:
			box(Vector3(tx - side * 0.12, 0.7 + k * 0.5, z0 + 0.3 + j * (len - 0.6) / 3.0), Vector3(0.12, 0.14, 0.2), [RED, TURQ, WARM, SODIUM][(j + k) % 4] * 0.9, 11)
	# store banne (toile) en pente + rive éclairée
	var tent_col: Color = [Color(0.5, 0.14, 0.1), Color(0.12, 0.34, 0.34), Color(0.4, 0.34, 0.12)][int(zc * 3.0) % 3]
	box(Vector3(tx - side * 0.65, 3.05, zc), Vector3(1.4, 0.07, len + 0.2), tent_col, 10, Basis(Vector3(0, 0, 1), -side * deg_to_rad(14.0)))
	box(Vector3(tx - side * 1.3, 2.75, zc), Vector3(0.08, 0.12, len + 0.2), c, 11)
	light(Vector3(tx - side * 0.9, 2.2, zc), c, 1.6, 4.2, 0.7)
	# enseigne néon et lame
	sign_at("neon_h_%d" % (int(zc * 2.0) % 8), Vector3(tx - side * 0.2, 3.7, zc), Basis(Vector3(0, 0, -side) if false else Vector3(0, 0, 1), Vector3.UP, Vector3(-side, 0, 0)) if side < 0.0 else Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(-1, 0, 0)), minf(len * 0.9, 3.2), 0.2)


func _shutter(side: float, fx: float, z0: float, z1: float) -> void:
	var zc := (z0 + z1) * 0.5
	var len := z1 - z0
	var tx := fx - side * 0.08
	var open_h := 1.0                                                                                     # rideau à moitié levé : lumière qui filtre dessous
	var h := 2.6 - open_h
	box(Vector3(tx, 0.2 + open_h * 0.0 + (2.6 - h * 0.5), zc), Vector3(0.12, h, len), Color(0.42, 0.44, 0.44), 12)
	var y := 2.6 - h
	while y < 2.6:
		box(Vector3(tx - side * 0.05, y + 0.05, zc), Vector3(0.05, 0.05, len + 0.02), Color(0.3, 0.32, 0.32), 12)
		y += 0.14
	box(Vector3(tx - side * 0.15, 2.75, zc), Vector3(0.25, 0.28, len + 0.2), DARK, 12)                    # caisson
	box(Vector3(tx - side * 0.04, 0.5 + open_h * 0.5 - 0.5, zc), Vector3(0.02, open_h, len - 0.2), WARM * 0.9, 11)   # lumière intérieure sous le rideau
	light(Vector3(tx - side * 1.0, 0.4, zc), WARM, 1.0, 3.5, 0.5)
	for k in 3:                                                                                             # graffitis / autocollants : plaques de couleur
		box(Vector3(tx - side * 0.09, 1.0 + rng.randf() * 1.2, z0 + rng.randf() * len), Vector3(0.02, 0.35, 0.5), [ACID, RED, TURQ][k] * 0.55, 10)
	poster(Vector3(tx - side * 0.1, 3.4, zc + len * 0.25), Basis(Vector3(0, 0, 1) * 1.0, Vector3.UP, Vector3(-side, 0, 0)) if side < 0.0 else Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(-1, 0, 0)), int(zc))


func _noodle_bar(side: float, fx: float, z0: float, z1: float, n: Basis) -> void:
	var zc := (z0 + z1) * 0.5
	var len := z1 - z0
	var tx := fx - side * 0.1
	var nb := Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)) if side < 0.0 else Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(-1, 0, 0))
	# l'échoppe : cuisine ouverte au fond, comptoir en L, tabourets, marmite qui fume, lanternes, menu lumineux
	box(Vector3(tx, 1.3, zc), Vector3(0.2, 2.5, len + 0.3), DARK, 12)
	box(Vector3(tx - side * 0.07, 1.35, zc), Vector3(0.05, 2.1, len - 0.2), WARM * 0.95, 11)
	box(Vector3(tx - side * 0.5, 0.5, zc), Vector3(0.7, 1.0, len - 0.3), Color(0.5, 0.5, 0.48), 10)       # comptoir inox
	box(Vector3(tx - side * 0.5, 1.03, zc), Vector3(0.82, 0.07, len - 0.2), Color(0.72, 0.72, 0.7), 10)
	cyl(Vector3(tx - side * 0.5, 1.28, zc - 0.5), 0.28, 0.5, Color(0.6, 0.6, 0.58), 10, 12)               # marmite
	cyl(Vector3(tx - side * 0.5, 1.28, zc + 0.6), 0.22, 0.4, Color(0.5, 0.5, 0.5), 10, 12)
	for k in 4:                                                                                             # tabourets
		var zz := z0 + 0.5 + k * (len - 1.0) / 3.0
		cyl(Vector3(tx - side * 1.35, 0.3, zz), 0.17, 0.05, RED * 0.75, 10, 8)
		cyl(Vector3(tx - side * 1.35, 0.15, zz), 0.04, 0.3, DARK, 12, 6)
	box(Vector3(tx - side * 1.0, 0.5, zc), Vector3(0.04, 0.04, len), DARK, 12)
	# auvent de tôle ondulée + lanternes rouges + menu
	box(Vector3(tx - side * 0.9, 2.95, zc), Vector3(1.8, 0.06, len + 0.3), Color(0.35, 0.4, 0.38), 10, Basis(Vector3(0, 0, 1), -side * deg_to_rad(8.0)))
	for k in 3:
		var zz2 := z0 + 0.4 + k * (len - 0.8) / 2.0
		cyl(Vector3(tx - side * 1.4, 2.55, zz2), 0.17, 0.34, RED, 11, 8)
		box(Vector3(tx - side * 1.4, 2.78, zz2), Vector3(0.04, 0.2, 0.04), DARK, 12)
	light(Vector3(tx - side * 1.3, 2.4, zc), RED * 0.9 + WARM * 0.1, 2.0, 5.0, 1.0)
	light(Vector3(tx - side * 0.9, 1.4, zc), WARM, 1.6, 4.0, 0.8)
	sign_at("neon_h_%d" % 5, Vector3(tx - side * 1.0, 3.55, zc), nb, minf(len * 0.9, 3.0), 0.25)
	_steam(Vector3(tx - side * 0.5, 1.55, zc - 0.5))


func _repair_shop(side: float, fx: float, z0: float, z1: float, n: Basis) -> void:
	var zc := (z0 + z1) * 0.5
	var len := z1 - z0
	var tx := fx - side * 0.1
	box(Vector3(tx, 1.2, zc), Vector3(0.2, 2.4, len + 0.2), DARK, 12)
	box(Vector3(tx - side * 0.07, 1.0, zc), Vector3(0.04, 1.4, len - 0.3), TURQ * 0.8, 11)
	# établi encombré : pièces, écrans, câbles qui pendent, cadre de vélo accroché
	box(Vector3(tx - side * 0.55, 0.85, zc), Vector3(0.7, 0.08, len - 0.2), Color(0.35, 0.25, 0.16), 10)
	for k in 6:
		box(Vector3(tx - side * (0.5 + rng.randf() * 0.2), 1.0 + rng.randf() * 0.2, z0 + 0.25 + k * (len - 0.5) / 5.0), Vector3(0.22, 0.2 + rng.randf() * 0.15, 0.25), [METAL, RUST, DARK][k % 3], 10)
	box(Vector3(tx - side * 0.15, 1.8, zc - len * 0.2), Vector3(0.05, 0.5, 0.7), TURQ, 11)                # écrans muraux
	box(Vector3(tx - side * 0.15, 1.8, zc + len * 0.2), Vector3(0.05, 0.5, 0.7), ACID * 0.8, 11)
	for k in 5:                                                                                             # câbles qui pendent du linteau
		cable(Vector3(tx - side * 0.3, 2.45, z0 + 0.3 + k * 0.55), Vector3(tx - side * 0.3, 1.5 + rng.randf() * 0.5, z0 + 0.45 + k * 0.55), 0.0, 0.03)
	rod(Vector3(tx - side * 1.4, 0.05, zc + 0.2), Vector3(tx - side * 1.4, 0.8, zc + 0.9), 0.05, DARK)   # vélo adossé
	rod(Vector3(tx - side * 1.4, 0.8, zc + 0.9), Vector3(tx - side * 1.4, 0.8, zc + 0.1), 0.05, DARK)
	rod(Vector3(tx - side * 1.4, 0.8, zc + 0.1), Vector3(tx - side * 1.4, 0.05, zc - 0.5), 0.05, DARK)
	cyl(Vector3(tx - side * 1.4, 0.3, zc + 0.95), 0.0, 0.0, DARK, 12, 3)
	light(Vector3(tx - side * 0.9, 1.5, zc), TURQ, 1.6, 4.0, 0.7)
	var nb := Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)) if side < 0.0 else Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(-1, 0, 0))
	sign_at("neon_h_2", Vector3(tx - side * 0.2, 3.2, zc), nb, minf(len * 0.9, 3.4), 0.0)


func _door_block(side: float, fx: float, z0: float, z1: float, n: Basis) -> void:
	# entrée d'immeuble : porte blindée, boîtes aux lettres, interphone, ampoule nue, marche, niche d'autel avec bougies
	var zc := (z0 + z1) * 0.5
	var tx := fx - side * 0.1
	box(Vector3(tx - side * 0.02, 1.2, zc), Vector3(0.18, 2.4, 1.3), Color(0.18, 0.2, 0.2), 12)
	box(Vector3(tx - side * 0.12, 1.1, zc), Vector3(0.05, 2.1, 1.0), Color(0.3, 0.34, 0.32), 10)
	box(Vector3(tx - side * 0.16, 1.1, zc), Vector3(0.03, 1.8, 0.06), DARK, 12)
	box(Vector3(tx - side * 0.3, 0.1, zc), Vector3(0.6, 0.2, 1.5), CONC * 0.8, 10)                         # marche
	for k in 8:                                                                                             # boîtes aux lettres
		box(Vector3(tx - side * 0.1, 1.0 + (k / 4) * 0.28, zc + 1.0 + (k % 4) * 0.24), Vector3(0.1, 0.22, 0.2), Color(0.45, 0.4, 0.2) if k % 3 else Color(0.2, 0.3, 0.34), 10)
	box(Vector3(tx - side * 0.12, 1.6, zc - 1.0), Vector3(0.05, 0.3, 0.2), TURQ, 11)                       # interphone
	cyl(Vector3(tx - side * 0.5, 2.75, zc), 0.07, 0.14, WARM, 11, 8)                                       # ampoule nue
	light(Vector3(tx - side * 0.6, 2.7, zc), WARM, 1.5, 4.0, 1.0)
	box(Vector3(tx - side * 0.1, 0.65, zc - 1.6), Vector3(0.2, 0.7, 0.5), Color(0.08, 0.08, 0.09), 12)    # niche d'autel
	box(Vector3(tx - side * 0.2, 0.7, zc - 1.6), Vector3(0.04, 0.1, 0.06), RED, 11)
	box(Vector3(tx - side * 0.2, 0.7, zc - 1.75), Vector3(0.04, 0.1, 0.06), SODIUM, 11)
	light(Vector3(tx - side * 0.5, 0.8, zc - 1.6), SODIUM, 0.6, 1.6, 0.4)


func _upper_floors(side: float) -> void:
	var arr: Array = WEST if side < 0.0 else EAST
	for s in arr:
		var z0: float = max(float(s["z0"]), 0.0) + 0.3
		var z1: float = min(float(s["z1"]), LEN + 1.0) - 0.3
		if z1 - z0 < 1.5:
			continue
		var h: float = s["h"]
		var floors := int((minf(h, 20.0) - 4.2) / 3.1)
		for f in floors:
			var y := 4.4 + f * 3.1
			var fxy := face_x(side, (z0 + z1) * 0.5, y + 1.0)
			for k in int((z1 - z0) / 1.8):
				var z := z0 + 0.9 + k * 1.8
				var r := rng.randf()
				var x := fxy - side * 0.2
				if r < 0.24:                                                                                # climatiseur sur console
					box(Vector3(x - side * 0.2, y + 0.9, z), Vector3(0.45, 0.5, 0.8), Color(0.72, 0.72, 0.7), 10)
					box(Vector3(x - side * 0.44, y + 0.9, z), Vector3(0.03, 0.36, 0.55), DARK, 12)
					rod(Vector3(x, y + 0.5, z - 0.3), Vector3(x - side * 0.3, y + 0.62, z - 0.3), 0.04, DARK)
				elif r < 0.44:                                                                              # cage de balcon (grille) + objets
					box(Vector3(x - side * 0.45, y + 0.5, z), Vector3(0.9, 0.06, 1.3), METAL, 10)
					box(Vector3(x - side * 0.88, y + 1.0, z), Vector3(0.04, 1.0, 1.3), DARK, 12)
					for j in 5:
						box(Vector3(x - side * 0.88, y + 1.0, z - 0.58 + j * 0.29), Vector3(0.03, 1.0, 0.03), DARK, 12)
					box(Vector3(x - side * 0.5, y + 1.55, z), Vector3(0.9, 0.04, 1.3), DARK, 12)
					if rng.randf() < 0.6:                                                                    # linge
						rod(Vector3(x - side * 0.7, y + 1.45, z - 0.6), Vector3(x - side * 0.7, y + 1.45, z + 0.6), 0.02, DARK)
						for j in 3:
							box(Vector3(x - side * 0.7, y + 1.15, z - 0.4 + j * 0.4), Vector3(0.03, 0.5, 0.3), [Color(0.7, 0.7, 0.68), Color(0.2, 0.32, 0.4), Color(0.5, 0.2, 0.16)][j], 10)
				elif r < 0.56:                                                                              # rideau de tôle / persienne ajoutée
					box(Vector3(x - side * 0.05, y + 1.2, z), Vector3(0.1, 1.2, 1.2), Color(0.34, 0.4, 0.38), 10)
				elif r < 0.64:
					box(Vector3(x - side * 0.1, y + 1.1, z), Vector3(0.06, 0.8, 1.0), WARM * 0.7, 11)      # fenêtre rajoutée, allumée, au cadre sombre
					box(Vector3(x - side * 0.05, y + 1.1, z), Vector3(0.12, 0.95, 1.15), DARK, 12)
			if rng.randf() < 0.5:                                                                           # boîtier électrique avec câbles
				box(Vector3(fxy - side * 0.25, y + 0.6, z0 + rng.randf() * (z1 - z0)), Vector3(0.3, 0.5, 0.3), Color(0.3, 0.34, 0.32), 10)
		# affiches et enseignes verticales en hauteur
		sign_at("neon_v_%d" % (int(z0) % 5), Vector3(face_x(side, z0 + 1.0, 9.0) - side * 0.9, 7.6, z0 + 1.0), Basis(Vector3(0, 0, 1) if true else Vector3.ZERO, Vector3.UP, Vector3(-1, 0, 0)) if side < 0.0 else Basis(Vector3(0, 0, -1), Vector3.UP, Vector3(-1, 0, 0)), 1.0, 0.0, true)
		box(Vector3(face_x(side, z0 + 1.0, 9.0) - side * 0.45, 7.6 + 1.0, z0 + 1.0), Vector3(0.9, 0.05, 0.05), DARK, 12)


func _pipes(side: float) -> void:
	# faisceaux de tuyaux verticaux sur toute la hauteur, avec colliers, coudes, compteurs et boîtes de jonction
	var arr: Array = WEST if side < 0.0 else EAST
	for s in arr:
		var z0: float = max(float(s["z0"]), 0.0)
		var z1: float = min(float(s["z1"]), LEN + 1.0)
		if z1 - z0 < 2.0:
			continue
		var top: float = min(float(s["h"]) - 1.0, 24.0)
		for k in rng.randi_range(2, 3):
			var z := z0 + 0.4 + rng.randf() * (z1 - z0 - 0.8)
			var rr := rng.randf_range(0.05, 0.12)
			var col: Color = [Color(0.4, 0.42, 0.42), RUST, Color(0.3, 0.36, 0.38)][k % 3]
			var yb := 0.0
			var yt := top
			var px := face_x(side, z, 1.0) - side * (rr + 0.04)
			if top > OVER_Y:                                                                                 # le tuyau suit le surplomb : deux coudes
				var px2 := face_x(side, z, OVER_Y + 1.0) - side * (rr + 0.04)
				cyl(Vector3(px, (OVER_Y - 1.0) * 0.5, z), rr, OVER_Y - 1.0, col, 12, 8)
				rod(Vector3(px, OVER_Y - 1.0, z), Vector3(px2, OVER_Y + 0.2, z), rr * 2.0, col)
				cyl(Vector3(px2, (OVER_Y + 0.2 + top) * 0.5, z), rr, top - OVER_Y - 0.2, col, 12, 8)
			else:
				cyl(Vector3(px, top * 0.5, z), rr, top, col, 12, 8)
			var y := 0.8
			while y < min(top, OVER_Y - 1.0):
				box(Vector3(px, y, z), Vector3(rr * 2.8, 0.07, rr * 2.8), DARK, 12)
				y += 1.6
			if k == 0:
				box(Vector3(px - side * 0.08, 1.4, z + 0.3), Vector3(0.22, 0.3, 0.2), Color(0.55, 0.52, 0.2), 10)   # compteur de gaz
				box(Vector3(px - side * 0.14, 1.5, z + 0.3), Vector3(0.04, 0.12, 0.12), ACID, 11)
			if k == 1:
				box(Vector3(px - side * 0.1, 2.0, z - 0.2), Vector3(0.3, 0.5, 0.2), Color(0.28, 0.3, 0.3), 10)    # boîte de jonction
				for j in 3:
					cable(Vector3(px - side * 0.1, 1.7, z - 0.2 + j * 0.08), Vector3(px - side * 0.1, 0.4 + j * 0.2, z + 0.2 + j * 0.15), 0.0, 0.03)


func _east_stairs() -> void:
	# escalier de secours extérieur en zigzag sur la façade est (z 3.6-8.0), 4 volées, paliers, garde-corps
	var z0 := 4.2
	var x0 := face_x(1.0, 5.0, 1.0) - 0.6
	var levels := 4
	for l in levels:
		var y0 := 0.4 + l * 2.6
		var dir := 1.0 if l % 2 == 0 else -1.0
		var za := z0 + (0.0 if dir > 0.0 else 3.4)
		var zb := z0 + (3.4 if dir > 0.0 else 0.0)
		for st in 12:
			var t := float(st) / 11.0
			box(Vector3(x0, y0 + t * 2.4, lerpf(za, zb, t)), Vector3(0.9, 0.05, 0.27), Color(0.34, 0.36, 0.36), 12)
		rod(Vector3(x0 - 0.45, y0 + 0.9, za), Vector3(x0 - 0.45, y0 + 3.3, zb), 0.05, DARK)               # main courante
		rod(Vector3(x0 - 0.4, y0, za), Vector3(x0 - 0.4, y0 + 2.4, zb), 0.12, DARK)                         # limon
		box(Vector3(x0, y0 + 2.4, zb + dir * 0.45), Vector3(0.95, 0.05, 0.9), Color(0.3, 0.32, 0.32), 12)   # palier
		box(Vector3(x0 - 0.46, y0 + 2.95, zb + dir * 0.45), Vector3(0.04, 0.06, 0.9), DARK, 12)
		for p in 4:
			var t2 := float(p) / 3.0
			box(Vector3(x0 - 0.45, y0 + 0.5 + t2 * 2.4, lerpf(za, zb, t2)), Vector3(0.03, 0.9, 0.03), DARK, 12)
	light(Vector3(x0 - 0.6, 3.0, z0 + 1.5), Color(0.8, 1.0, 0.9), 1.2, 3.5, 0.6)


func _overhead() -> void:
	# nappes de câbles, auvents de fortune, perches de linge, guirlandes, enseignes en travers : la voûte de la ruelle
	for k in 34:
		var z := 1.0 + rng.randf() * 22.0
		var y := rng.randf_range(4.2, 15.0)
		var xa := face_x(-1.0, z, y) + 0.05
		var xb := face_x(1.0, z, y) - 0.05
		var thick := 0.03 if k % 5 else 0.07
		var dz := rng.randf_range(-1.2, 1.2)
		cable(Vector3(xa, y, z), Vector3(xb, y + rng.randf_range(-0.6, 0.8), z + dz), rng.randf_range(0.3, 1.1), thick)
	for k in 9:                                                                                             # gros faisceaux longitudinaux le long des murs
		var side := -1.0 if k % 2 == 0 else 1.0
		var y := 6.0 + k * 0.9
		var x := face_x(side, 10.0, y) - side * 0.3
		for j in 3:
			cable(Vector3(x - side * j * 0.05, y, -1.0), Vector3(x - side * j * 0.05, y - 0.4, 22.0), 0.35, 0.04)
	# auvents/bâches tendus d'un mur à l'autre, qui se chevauchent
	var tarps := [{"z": 6.4, "y": 6.8, "c": Color(0.12, 0.34, 0.36)}, {"z": 9.6, "y": 7.9, "c": Color(0.5, 0.2, 0.12)}, {"z": 14.2, "y": 6.4, "c": Color(0.3, 0.32, 0.34)}, {"z": 18.5, "y": 8.4, "c": Color(0.4, 0.36, 0.14)}]
	for t in tarps:
		var z: float = t["z"]
		var y: float = t["y"]
		var xa2 := face_x(-1.0, z, y)
		var xb2 := face_x(1.0, z, y)
		var w := xb2 - xa2
		box(Vector3((xa2 + xb2) * 0.5, y, z), Vector3(w * 0.96, 0.05, 2.2), t["c"], 10, Basis(Vector3(0, 0, 1), deg_to_rad(rng.randf_range(-6.0, 6.0))) * Basis(Vector3(1, 0, 0), deg_to_rad(5.0)))
		for e in [-1.0, 1.0]:
			rod(Vector3(xa2 + (w * 0.5 + e * w * 0.48) , y + 0.0, z - 1.1), Vector3(xa2 + (w * 0.5 + e * w * 0.48), y + 0.9, z - 1.1), 0.05, DARK)
		for j in 5:                                                                                         # franges et gouttes
			box(Vector3(xa2 + w * (0.12 + j * 0.19), y - 0.25, z + 1.12), Vector3(0.05, 0.4, 0.04), t["c"] * 0.8, 10)
	# perches de bambou horizontales avec linge
	for k in 5:
		var z := 2.5 + k * 4.2 + rng.randf()
		var y := rng.randf_range(5.2, 9.5)
		var side := -1.0 if k % 2 == 0 else 1.0
		var xs := face_x(side, z, y) - side * 0.15
		rod(Vector3(xs, y, z), Vector3(xs - side * 1.7, y + 0.3, z + 0.2), 0.06, Color(0.5, 0.4, 0.2))
		for j in 4:
			box(Vector3(xs - side * (0.4 + j * 0.35), y - 0.45 + 0.1 * j * 0.3, z + 0.1), Vector3(0.03, 0.8, 0.28), [Color(0.7, 0.7, 0.68), Color(0.18, 0.3, 0.38), Color(0.55, 0.18, 0.14), Color(0.5, 0.5, 0.2)][(j + k) % 4], 10)
	# guirlandes d'ampoules
	for k in 3:
		var z := 5.0 + k * 6.5
		var y := 4.1
		var xa3 := face_x(-1.0, z, y)
		var xb3 := face_x(1.0, z + 1.0, y)
		var cc: Color = [WARM, SODIUM, TURQ][k]
		for j in range(1, 14):
			var t := j / 14.0
			box(Vector3(lerpf(xa3, xb3, t), y - sin(t * PI) * 0.45, lerpf(z, z + 1.0, t)), Vector3(0.1, 0.1, 0.1), cc, 11)
		cable(Vector3(xa3, y, z), Vector3(xb3, y, z + 1.0), 0.45, 0.02)
		light(Vector3(0, y - 0.3, z + 0.5), cc, 0.9, 3.5, 0.6)
	# enseignes en drapeau, perpendiculaires aux murs, avec bras de fixation
	var flags := [{"s": -1.0, "z": 2.2, "y": 5.2, "n": "neon_v_0"}, {"s": 1.0, "z": 6.0, "y": 6.0, "n": "neon_v_3"}, {"s": -1.0, "z": 10.6, "y": 5.4, "n": "neon_v_1"}, {"s": 1.0, "z": 14.4, "y": 5.0, "n": "neon_v_4"}, {"s": -1.0, "z": 15.0, "y": 7.0, "n": "neon_v_2"}]
	for f in flags:
		var sd: float = f["s"]
		var z: float = f["z"]
		var y: float = f["y"]
		var fxx := face_x(sd, z, y)
		rod(Vector3(fxx, y + 0.8, z), Vector3(fxx - sd * 1.0, y + 0.8, z), 0.06, DARK)
		sign_at(String(f["n"]), Vector3(fxx - sd * 1.0, y, z), Basis(Vector3(0, 0, 1), Vector3.UP, Vector3(-1, 0, 0)) if true else Basis.IDENTITY, 0.9, 0.1, true, true)
	# passerelle piétonne couverte, haut du fond (relie les deux immeubles)
	var bz := 19.0
	var bxa := face_x(-1.0, bz, 10.0)
	var bxb := face_x(1.0, bz, 10.0)
	box(Vector3((bxa + bxb) * 0.5, 10.2, bz), Vector3(bxb - bxa + 0.4, 2.3, 1.7), Color(0.28, 0.3, 0.31), 12)
	box(Vector3((bxa + bxb) * 0.5, 10.5, bz - 0.86), Vector3(bxb - bxa - 0.6, 0.6, 0.03), TURQ, 11)
	box(Vector3((bxa + bxb) * 0.5, 10.5, bz + 0.86), Vector3(bxb - bxa - 0.6, 0.6, 0.03), WARM, 11)
	for k in 3:
		rod(Vector3(bxa + (bxb - bxa) * (0.2 + 0.3 * k), 9.0, bz - 0.8), Vector3(bxa + (bxb - bxa) * (0.2 + 0.3 * k), 11.2, bz - 0.8), 0.1, DARK)
	light(Vector3(0, 9.4, bz), TURQ, 1.4, 5.0, 1.0)


func _street_props() -> void:
	# sacs, cartons, caisses, bidons, vélo, scooter, distributeurs, bouche de vapeur : sémantique au pied des murs, jamais dans l'axe du chemin
	for side in [-1.0, 1.0]:
		var fxw := W + 0.0
		for k in 9:
			var z := 1.5 + rng.randf() * 18.0
			var fx := face_x(side, z, 0.0)
			var x := fx - side * rng.randf_range(0.3, 0.7)
			if k % 3 == 0:                                                                                  # tas de sacs poubelle
				for j in 4:
					box(Vector3(x - side * rng.randf() * 0.2, 0.25 + (j / 3) * 0.2, z + (j % 3) * 0.3 - 0.3), Vector3(0.45, 0.4, 0.4), Color(0.05, 0.05, 0.06) if j % 2 else Color(0.08, 0.1, 0.12), 12, Basis(Vector3.UP, rng.randf() * 2.0))
			elif k % 3 == 1:                                                                                # cartons empilés
				for j in 3:
					box(Vector3(x, 0.2 + j * 0.34, z), Vector3(0.6 - j * 0.08, 0.32, 0.5), Color(0.5, 0.4, 0.28) * rng.randf_range(0.8, 1.05), 10, Basis(Vector3.UP, rng.randf() * 0.4))
			else:                                                                                           # bidons et caisses
				for j in 3:
					cyl(Vector3(x - side * j * 0.04, 0.45, z + j * 0.32), 0.22, 0.9, [Color(0.2, 0.3, 0.34), RUST, Color(0.3, 0.36, 0.2)][j], 10, 8)
	# distributeurs lumineux adossés à l'ouest, bouche de vapeur au fond, bacs de recyclage
	for j in 2:
		var zv := 1.6 + j * 1.0
		var fxv := face_x(-1.0, zv, 0.0)
		var vc := TURQ if j == 0 else SODIUM
		box(Vector3(fxv + 0.45, 0.95, zv), Vector3(0.75, 1.9, 0.9), Color(0.2, 0.22, 0.23), 12)
		box(Vector3(fxv + 0.84, 1.05, zv), Vector3(0.04, 1.3, 0.7), vc * 0.9, 11)
		light(Vector3(fxv + 1.3, 1.2, zv), vc, 1.3, 3.0, 0.6)
	box(Vector3(1.0, 0.35, 16.8), Vector3(0.5, 0.7, 0.5), Color(0.35, 0.37, 0.37), 12)
	box(Vector3(1.0, 0.72, 16.8), Vector3(0.6, 0.06, 0.6), DARK, 12)
	_steam(Vector3(1.0, 0.85, 16.8))
	_steam(Vector3(-1.1, 0.9, 6.0))
	# scooter garé au centre-gauche
	box(Vector3(-0.9, 0.42, 14.8), Vector3(0.3, 0.45, 1.1), Color(0.22, 0.26, 0.3), 10)
	box(Vector3(-0.9, 0.88, 14.4), Vector3(0.1, 0.5, 0.5), DARK, 12)
	box(Vector3(-0.9, 0.7, 14.15), Vector3(0.1, 0.1, 0.1), RED, 11)
	# lampe de rue solitaire côté entrée : la lumière sodium qui entre
	light(Vector3(0.0, 5.0, -1.0), SODIUM, 2.6, 11.0, 1.2)
	# lampes à hauteur d'homme : veilleuses sur les murs
	for z in [7.0, 11.5, 16.0]:
		box(Vector3(face_x(1.0, z, 1.0) - 0.15, 2.3, z), Vector3(0.12, 0.2, 0.14), SODIUM, 11)
		light(Vector3(face_x(1.0, z, 1.0) - 0.7, 2.2, z), SODIUM, 1.1, 3.0, 0.7)


# ---------------------------------------------------------------- vapeur

func _steam(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = 14
	p.lifetime = 3.4
	p.preprocess = 3.4
	p.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 6, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.04
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 16.0
	pm.initial_velocity_min = 0.15
	pm.initial_velocity_max = 0.35
	pm.gravity = Vector3(0.03, 0.04, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	var sc := Curve.new()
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
	ramp.add_point(0.2, Color(1, 1, 1, 0.8))
	ramp.add_point(0.6, Color(1, 1, 1, 0.4))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45) * K * 2.4 * K * 2.4 / (K * 2.4)
	var m := StandardMaterial3D.new()
	m.albedo_texture = HD2DMaterials.load_texture("res://assets/sprites/urban/steam_sheet.png", false)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.particles_anim_h_frames = 4
	m.particles_anim_v_frames = 1
	m.particles_anim_loop = false
	m.roughness = 1.0
	q.material = m
	p.draw_pass_1 = q
	p.position = pos * K
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
