extends Node3D
## Scène de référence « forêt » (composée à la main, non générique) : sentier sinueux qui monte à travers une forêt dense, trois plans
## (premier plan flou et imposant, plan intermédiaire net avec le personnage et la clairière, fond progressivement noyé de brume),
## plusieurs niveaux de relief, canopée presque continue, lumière filtrée en rayons.
## Arbres = troncs/branches/racines en géométrie 3D (assets/meshes/tree_*.glb) + feuillage en sprites pixel art multicouches posés
## sur les pointes de branches listées dans le JSON voisin de chaque GLB.

const W := 64
const D := 72
const RES := 2
const SPRITE_DIR := "res://assets/sprites/foliage/"
const VEG_DIR := "res://assets/sprites/veg/"

var renderer: HD2DRenderer
var cam: HD2DCamera
var terrain: HD2DTerrain
var player: CharacterBody3D

var _rng := RandomNumberGenerator.new()
var _nz := FastNoiseLite.new()
var _kinds := PackedByteArray()
var _sprites: Dictionary = {}              # nom -> {"t": Array[Transform3D], "c": Array[Color]}
var _trunks: Dictionary = {}               # variante -> Array[Transform3D]
var _tips_cache: Dictionary = {}
var _trees: Array[Vector3] = []            # x, z, rayon
var _bodies: StaticBody3D
var _tree_count := 0
const CLEARING := Vector2(0.0, 36.0)       # centre x fixé dans _ready (suit le chemin)
var _clear_c := Vector2.ZERO
const CLEAR_R := Vector2(7.2, 5.4)

const TREE_SCALE := 0.7                    # les arbres sont à l'échelle du personnage (qui mesure 0,7 unité) : assez petits pour que les couronnes entrent dans le cadre
const TRUNK_R := {"oak": 0.55, "giant": 0.9, "beech": 0.4, "birch": 0.25, "pine": 0.35, "twisted": 0.5, "dead": 0.35}


func _ready() -> void:
	_rng.seed = 7
	_nz.seed = 11
	_nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_nz.frequency = 0.11
	_clear_c = Vector2(path_x(37.0) + 1.5, 37.0)
	_build_renderer()
	_build_terrain()
	_bodies = StaticBody3D.new()
	_bodies.name = "Colliders"
	add_child(_bodies)
	_build_gameplay_props()
	_build_foreground()
	_scatter_trees()
	_scatter_understory()
	_flush_trunks()
	_flush_sprites()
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
	var capture := HD2DCapture.new()
	add_child(capture)
	capture.run_if_requested(_apply_shot)


## Les captures passent une « heure » : on la traduit en preset forestier.
func _apply_shot(h: float) -> void:
	renderer.set_lighting_preset("forest" if h < 15.0 else ("forest_golden" if h < 20.0 else "forest_night"))


func _build_renderer() -> void:
	renderer = HD2DRenderer.new()
	renderer.name = "Renderer"
	var rp := HD2DRenderProfile.new()
	rp.profile_name = "forest"
	rp.fog_density = 0.008
	rp.fog_aerial_perspective = 0.55
	rp.volumetric_fog_density = 0.014
	rp.volumetric_fog_anisotropy = 0.72
	rp.volumetric_fog_length = 80.0
	rp.ssao_radius = 1.5
	rp.ssao_intensity = 2.0
	rp.dof_amount = 0.38
	rp.dof_far_start = 1.05
	rp.dof_far_transition = 1.5
	rp.dof_near_end = 0.62
	rp.dof_near_transition = 0.5
	rp.glow_intensity = 0.5
	rp.exposure = 1.0
	rp.vignette = 0.22
	renderer.render_profile = rp
	renderer.lighting_profile = HD2DLightingPresets.make("forest")
	add_child(renderer)
	renderer.set_lighting_preset("forest")


# ---------------------------------------------------------------- relief

func _n(x: float, z: float, f: float, off := 0.0) -> float:
	return _nz.get_noise_2d(x * f / 0.11 + off, z * f / 0.11 + off) * 0.5 + 0.5


func _ramp(d: float, w: float) -> float:
	return smoothstep(-w, w, d)


## Le sentier serpente du sud (premier plan) vers le nord (fond) et franchit deux gradins par des rampes.
func path_x(z: float) -> float:
	return 31.0 + 5.2 * sin(z * 0.115 + 0.6) + 2.4 * sin(z * 0.29 + 2.0)


func _terrain_h(x: float, z: float) -> float:
	var dxp := x - path_x(z)
	var h := 1.2 + (_n(x, z, 0.06) - 0.5) * 0.9 + (_n(x, z, 0.2, 20.0) - 0.5) * 0.25
	var pw := exp(-pow(dxp / 2.8, 2.0))
	# deux gradins vers le nord : falaises raides ailleurs, rampe douce sur le sentier
	h += 1.9 * _ramp(26.0 + (_n(x, 0, 0.3, 5.0) - 0.5) * 5.0 - z, lerpf(0.7 + _n(x, 9, 0.35) * 0.9, 4.6, pw))
	h += 2.1 * _ramp(13.0 + (_n(x, 0, 0.3, 45.0) - 0.5) * 5.0 - z, lerpf(0.7 + _n(x, 17, 0.35) * 0.9, 4.8, pw))
	# talus ouest : berge montante, flancs rocheux
	var bank_mask := smoothstep(16.0, 24.0, z) * (1.0 - smoothstep(52.0, 60.0, z))
	h += 2.4 * bank_mask * _ramp(path_x(z) - 8.5 + (_n(z, 3, 0.25) - 0.5) * 4.0 - x, 0.8 + _n(z, 7, 0.3) * 1.2)
	# creux à l'est
	h -= 0.55 * exp(-(pow((x - (path_x(z) + 11.0)) / 5.5, 2.0) + pow((z - 44.0) / 6.0, 2.0)))
	# bords du monde
	h += 2.6 * _ramp(5.0 - x, 1.2) + 2.6 * _ramp(x - (W - 5.0), 1.2) + 2.4 * _ramp(5.0 - z, 1.5)
	# chemin creux
	h -= 0.2 * exp(-pow(dxp / 1.5, 2.0))
	# monticules rocheux
	for o in [[43.0, 30.0, 2.8, 1.6], [13.5, 41.0, 2.3, 1.3], [39.0, 49.0, 2.6, 1.2], [22.0, 22.0, 2.0, 1.3], [46.0, 18.0, 3.0, 1.8]]:
		var d: float = Vector2(x - float(o[0]), z - float(o[1])).length() / float(o[2])
		h += float(o[3]) * (1.0 - smoothstep(0.5, 1.0, d)) * (0.85 + 0.3 * _n(x, z, 0.4, 3.0))
	# clairière : replat de jeu
	var cd := sqrt(pow((x - _clear_c.x) / CLEAR_R.x, 2.0) + pow((z - _clear_c.y) / CLEAR_R.y, 2.0))
	h = lerpf(h, 1.55, 1.0 - smoothstep(0.55, 1.1, cd))
	return h


func _in_clearing(x: float, z: float, scale := 1.0) -> bool:
	return pow((x - _clear_c.x) / (CLEAR_R.x * scale), 2.0) + pow((z - _clear_c.y) / (CLEAR_R.y * scale), 2.0) < 1.0


func _kind_at(cx: float, cz: float) -> int:
	var dx := absf(cx - path_x(cz))
	var wob := (_n(cx, cz, 0.5, 8.0) - 0.5) * 0.9
	if dx < 1.15 + wob * 0.5:
		return 1
	if _in_clearing(cx, cz, 0.8):
		return 4 if _n(cx, cz, 0.3, 4.0) > 0.28 else 1
	if _in_clearing(cx, cz, 1.0) and _n(cx, cz, 0.4, 14.0) > 0.45:
		return 4
	if _n(cx, cz, 0.16, 31.0) > 0.58:
		return 2
	return 0


func _build_terrain() -> void:
	var nx := W * RES + 1
	var nz := D * RES + 1
	var hs := PackedFloat32Array()
	hs.resize(nx * nz)
	for iz in nz:
		for ix in nx:
			hs[iz * nx + ix] = _terrain_h(float(ix) / RES, float(iz) / RES)
	_kinds.resize(W * D)
	var img := Image.create(W, D, false, Image.FORMAT_R8)
	for z in D:
		for x in W:
			var k := _kind_at(x + 0.5, z + 0.5)
			_kinds[z * W + x] = k
			img.set_pixel(x, z, Color(k / 255.0, 0, 0))
	var top := ShaderMaterial.new()
	top.shader = load("res://addons/hd2d/shaders/terrain_splat.gdshader")
	top.set_shader_parameter("kind_map", ImageTexture.create_from_image(img))
	top.set_shader_parameter("map_size", Vector2(W, D))
	var names := ["moss_floor", "dirt", "leaf_litter", "cobble", "grass"]
	for i in names.size():
		var dir := "res://assets/textures/%s/" % names[i]
		top.set_shader_parameter("alb%d" % i, HD2DMaterials.load_texture(dir + "albedo.png", true))
		top.set_shader_parameter("nrm%d" % i, HD2DMaterials.load_texture(dir + "normal.png", true))
	top.set_shader_parameter("alb5", HD2DMaterials.load_texture("res://assets/textures/cliff/albedo.png", true))
	top.set_shader_parameter("uv_scale", Vector4(1.0 / HD2DMaterials.world_size("moss_floor"), 1.0 / HD2DMaterials.world_size("dirt"),
			1.0 / HD2DMaterials.world_size("leaf_litter"), 1.0 / HD2DMaterials.world_size("cobble")))
	top.set_shader_parameter("uv_scale4", 1.0 / HD2DMaterials.world_size("grass"))
	top.set_shader_parameter("uv_scale5", 1.0 / HD2DMaterials.world_size("cliff"))
	terrain = HD2DTerrain.new()
	terrain.name = "Terrain"
	terrain.material = top
	terrain.setup(W, D, RES, hs)
	add_child(terrain)
	terrain.build()


func kind_cell(x: int, z: int) -> int:
	return _kinds[clampi(z, 0, D - 1) * W + clampi(x, 0, W - 1)]


# ---------------------------------------------------------------- matériaux

func _moss_mat(tex: String, up := 1.1, low := 0.7, height := 1.4, bias := -0.2, darken := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://addons/hd2d/shaders/bark_moss.gdshader")
	m.set_shader_parameter("albedo_tex", HD2DMaterials.load_texture("res://assets/textures/%s/albedo.png" % tex, true))
	m.set_shader_parameter("uv_scale", 1.0 / HD2DMaterials.world_size(tex))
	m.set_shader_parameter("moss_up", up)
	m.set_shader_parameter("moss_low", low)
	m.set_shader_parameter("moss_height", height)
	m.set_shader_parameter("moss_bias", bias)
	m.set_shader_parameter("darken", darken)
	return m


func _mesh_of(glb: String) -> Mesh:
	var ps := load(glb) as PackedScene
	var root := ps.instantiate()
	var mesh: Mesh = null
	for n in root.find_children("*", "MeshInstance3D", true, false):
		mesh = (n as MeshInstance3D).mesh
		break
	root.queue_free()
	return mesh


# ---------------------------------------------------------------- arbres

func _tips(variant: String) -> Dictionary:
	if not _tips_cache.has(variant):
		var f := FileAccess.open("res://assets/meshes/%s.json" % variant, FileAccess.READ)
		_tips_cache[variant] = JSON.parse_string(f.get_as_text())
	return _tips_cache[variant]


func _add_sprite(name: String, pos: Vector3, s: float, col: Color, flip := false) -> void:
	if not _sprites.has(name):
		_sprites[name] = {"t": [], "c": []}
	var b := Basis().scaled(Vector3(-s if flip else s, s, s))
	_sprites[name]["t"].append(Transform3D(b, pos))
	_sprites[name]["c"].append(col)


func _place_tree(kind: String, x: float, z: float, scale: float, autumn := false, leaves := true) -> void:
	scale *= TREE_SCALE
	var variants := {"oak": 3, "giant": 2, "beech": 3, "birch": 3, "pine": 3, "twisted": 2, "dead": 2}
	var vi := _rng.randi_range(0, int(variants[kind]) - 1)
	var variant := "tree_%s_%d" % [kind, vi]
	var yaw := _rng.randf_range(0.0, TAU)
	var base := Vector3(x, terrain.height_at(x, z) - 0.12, z)
	if not _trunks.has(variant):
		_trunks[variant] = []
	_trunks[variant].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), base))
	var info := _tips(variant)
	var rot := Basis(Vector3.UP, yaw)
	var tint := _rng.randf_range(0.62, 0.82)
	var hue := Color(tint * _rng.randf_range(0.95, 1.05), tint, tint * _rng.randf_range(0.9, 1.0))
	for tip in (info["tips"] if (leaves and z < 52.0) else []):          # pas de feuillage collé à la caméra
		var p: Array = tip["p"]
		var tp := base + rot * (Vector3(float(p[0]), float(p[1]), float(p[2])) * scale)
		var r := float(tip["r"]) * scale
		var fam: String = tip["k"]
		var v := _rng.randi_range(0, 2)
		var fname := ""
		match fam:
			"conifer":
				fname = "conifer_%d" % v
			"light":
				fname = "light_%d" % v
			_:
				fname = ("autumn_%d" if autumn else ("beech_%d" if kind == "beech" else "oak_%d")) % v
		var sz := 3.0 if fam != "conifer" else 2.25               # largeur du sprite en unités (96 px / 72 px à 32 px par unité)
		var sc := clampf(r * 1.5 / sz * 1.0, 0.7, 1.35)
		var hh := (78.0 if fam != "conifer" else 52.0) / 32.0 * sc
		var jitter := Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf_range(-0.25, 0.25), 0.0)
		for layer in 3:
			var off := Vector3(0, 0, (layer - 1) * 0.75) + jitter * (1.0 + layer * 0.4)
			var pos := tp + off - Vector3(0, hh * 0.5, 0)
			_add_sprite("%s_l%d" % [fname, layer], pos, sc, hue * (1.0 - 0.04 * layer), _rng.randf() < 0.5)
	_trees.append(Vector3(x, z, 1.2 * scale))
	_tree_count += 1
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = float(TRUNK_R[kind]) * scale
	cyl.height = 3.0
	col.shape = cyl
	col.position = Vector3(x, base.y + 1.5, z)
	_bodies.add_child(col)


func _tree_ok(x: float, z: float, spacing: float) -> bool:
	if x < 1.0 or z < 1.0 or x > W - 1.0 or z > 51.0:
		return false
	if absf(x - path_x(z)) < (3.9 if z > 38.0 else 2.8) or _in_clearing(x, z, 1.08):      # couloir plus large sur l'approche : la caméra voit le héros
		return false
	if terrain.slope_at(x, z) > 0.5:
		return false
	for t in _trees:
		var r := maxf(spacing, t.z * 0.9)
		if Vector2(t.x - x, t.y - z).length_squared() < r * r:
			return false
	return true


func _build_foreground() -> void:
	# Imposants au premier plan, de part et d'autre du départ (volontairement près de la caméra : ils sortent du plan net et se floutent)
	var z0 := 54.5
	var lx := path_x(z0) - 6.6
	var rx := path_x(z0) + 7.2
	_place_tree("pine", lx - 1.0, z0, 2.0, false, false)        # troncs droits : les couronnes sortent du cadre
	_place_tree("pine", rx + 0.5, z0 + 1.0, 2.2, false, false)
	_place_tree("beech", path_x(51.0) - 7.5, 51.0, 1.5, false, true)
	_place_tree("beech", path_x(50.0) + 4.6, 50.0, 1.1)
	_add_sprite("shrub_dark_0", Vector3(lx - 0.6, terrain.height_at(lx - 0.6, z0 - 2.5), z0 - 2.5), 1.6, Color(0.55, 0.65, 0.55))
	_add_sprite("shrub_1", Vector3(rx - 1.0, terrain.height_at(rx - 1.0, z0 - 1.5), z0 - 1.5), 1.5, Color(0.5, 0.6, 0.5))
	for i in 4:
		var side := -1.0 if i % 2 == 0 else 1.0
		var fx := path_x(z0 - 3.0) + side * _rng.randf_range(3.2, 6.8)
		var fz := z0 - _rng.randf_range(0.5, 4.5)
		_add_sprite("fern_%d" % _rng.randi_range(0, 3), Vector3(fx, terrain.height_at(fx, fz), fz), _rng.randf_range(1.1, 1.5), Color(0.7, 0.78, 0.7))


func _scatter_trees() -> void:
	var target := 340
	var tries := 0
	while _tree_count < target and tries < 30000:
		tries += 1
		var x := _rng.randf_range(1.0, W - 1.0)
		var z := _rng.randf_range(1.0, D - 3.0)
		var dp := absf(x - path_x(z))
		# plus dense en s'éloignant du sentier ; léger éclaircissement près de la clairière
		var density := clampf((dp - 2.8) / 5.0, 0.35, 1.0)
		if _rng.randf() > density:
			continue
		var h := terrain.height_at(x, z)
		var kind := "oak"
		var q := _n(x, z, 0.1, 40.0)
		if h > 3.0 or z < 18.0 and q > 0.45:
			kind = "pine"
		elif q < 0.28:
			kind = "birch"
		elif q < 0.5:
			kind = "beech"
		elif _rng.randf() < 0.07:
			kind = "twisted"
		elif _rng.randf() < 0.04:
			kind = "dead"
		var spacing := 2.1 if kind in ["birch", "pine", "dead"] else 2.9
		if not _tree_ok(x, z, spacing):
			continue
		var s := _rng.randf_range(0.85, 1.25)
		if kind == "oak" and _rng.randf() < 0.1:
			_place_tree("oak", x, z, s, true)
		else:
			_place_tree(kind, x, z, s)
	print("arbres : ", _tree_count)


# ---------------------------------------------------------------- sous-bois, rochers, bois mort

func _free(x: float, z: float, corridor := 1.5) -> bool:
	if x < 0.8 or z < 0.8 or x > W - 0.8 or z > D - 0.8:
		return false
	if terrain.slope_at(x, z) > 0.55:
		return false
	return absf(x - path_x(z)) > corridor


func _scatter_understory() -> void:
	# rochers moussus : par grappes, plutôt au pied des talus et près des arbres
	var rmat := _moss_mat("cliff", 1.7, 0.6, 0.9, 0.12, 1.25)
	var rock_xf: Dictionary = {}
	for i in 9000:
		if rock_xf.size() > 0 and _count_xf(rock_xf) >= 46:
			break
		var x := _rng.randf_range(2.0, W - 2.0)
		var z := _rng.randf_range(4.0, D - 6.0)
		if not _free(x, z, 2.1) or _in_clearing(x, z, 0.9) or _n(x, z, 0.12, 77.0) < 0.52:
			continue
		var idx := _rng.randi_range(0, 3)
		var s := _rng.randf_range(0.45, 1.15)
		var key := "rock_%d" % idx
		if not rock_xf.has(key):
			rock_xf[key] = []
		rock_xf[key].append(Transform3D(Basis(Vector3.UP, _rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * s), Vector3(x, terrain.height_at(x, z) - 0.08, z)))
		var rc := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = 0.4 * s
		sh.height = 1.0
		rc.shape = sh
		rc.position = Vector3(x, terrain.height_at(x, z) + 0.4, z)
		_bodies.add_child(rc)
	for key in rock_xf:
		_multimesh_of(_mesh_of("res://assets/meshes/%s.glb" % key), rock_xf[key], rmat, "Rocks_" + key)
	# bois mort : troncs couchés, souches
	var bark := _moss_mat("bark", 1.0, 0.6, 0.6, -0.1, 1.0)
	var dead_xf: Dictionary = {}
	var spots := [[_clear_c.x - 5.5, _clear_c.y + 2.2, "log_0", 20.0], [_clear_c.x + 4.8, _clear_c.y - 3.0, "log_1", 110.0], [path_x(46.0) - 5.5, 46.0, "log_0", 70.0],
			[path_x(29.0) + 6.0, 29.0, "log_1", 160.0], [path_x(52.0) - 3.8, 51.0, "stump_0", 0.0], [_clear_c.x - 6.0, _clear_c.y - 1.5, "stump_0", 40.0],
			[path_x(22.0) + 5.0, 22.0, "stump_0", 0.0], [path_x(58.0) + 3.6, 58.5, "log_1", 30.0]]
	for sp in spots:
		var key: String = sp[2]
		if not dead_xf.has(key):
			dead_xf[key] = []
		var px: float = sp[0]
		var pz: float = sp[1]
		dead_xf[key].append(Transform3D(Basis(Vector3.UP, deg_to_rad(float(sp[3]))).scaled(Vector3.ONE * 1.1), Vector3(px, terrain.height_at(px, pz) - 0.05, pz)))
	for key in dead_xf:
		_multimesh_of(_mesh_of("res://assets/meshes/%s.glb" % key), dead_xf[key], bark, "Dead_" + key)
	# fougères, buissons, herbes, champignons, fleurs : par taches pilotées par le bruit, concentrées sous les arbres
	var count := 0
	for i in 9000:
		var x := _rng.randf_range(1.0, W - 1.0)
		var z := _rng.randf_range(1.0, D - 3.0)
		if not _free(x, z, 1.35):
			continue
		var k := kind_cell(int(x), int(z))
		var patch := _n(x, z, 0.2, 55.0)
		var shade := _tree_shade(x, z)
		var col := Color(0.46, 0.56, 0.46).lerp(Color(0.66, 0.74, 0.62), 1.0 - shade)
		var r := _rng.randf()
		if _in_clearing(x, z, 1.0):
			if r < 0.5 and k == 4:
				_add_sprite("tall_%d" % _rng.randi_range(0, 1), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.9, 1.3), Color.WHITE)
			elif r < 0.56:
				_add_sprite("flower_%d" % _rng.randi_range(0, 3), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.9, 1.2), Color.WHITE)
			continue
		if z > 49.0:
			continue
		if patch > 0.5 and r < 0.4:
			_add_sprite("fern_%d" % _rng.randi_range(0, 3), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.9, 1.6), col)
		elif patch > 0.42 and r < 0.52:
			var nm: String = ["shrub_0", "shrub_1", "shrub_2", "shrub_dark_0", "shrub_berry_0"][_rng.randi_range(0, 4)]
			_add_sprite(nm, Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.9, 1.5), col, _rng.randf() < 0.5)
		elif r < 0.6:
			_add_sprite("tall_%d" % _rng.randi_range(0, 1), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.7, 1.0), col)
		elif r < 0.82 and shade > 0.5:
			_add_sprite("mushroom_0", Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(1.0, 1.6), Color.WHITE)
		count += 1
	# tapis le long du sentier (lisière) : fougères et herbes plus basses
	for i in 500:
		var z := _rng.randf_range(6.0, D - 4.0)
		var side := -1.0 if _rng.randf() < 0.5 else 1.0
		var x := path_x(z) + side * _rng.randf_range(1.45, 2.6)
		if _in_clearing(x, z, 1.0):
			continue
		if _rng.randf() < 0.45:
			_add_sprite("fern_%d" % _rng.randi_range(0, 3), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.8, 1.3), Color(0.9, 0.95, 0.9))
		else:
			_add_sprite("tall_%d" % _rng.randi_range(0, 1), Vector3(x, terrain.height_at(x, z), z), _rng.randf_range(0.7, 1.1), Color.WHITE)


func _tree_shade(x: float, z: float) -> float:
	var s := 0.0
	for t in _trees:
		var d := Vector2(t.x - x, t.y - z).length()
		s = maxf(s, clampf(1.0 - d / 4.5, 0.0, 1.0))
	return s


func _count_xf(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += (d[k] as Array).size()
	return n


func _multimesh_of(mesh: Mesh, xfs: Array, mat: Material, node_name: String) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi := MultiMeshInstance3D.new()
	mi.name = node_name
	mi.multimesh = mm
	mi.material_override = mat
	add_child(mi)


func _flush_trunks() -> void:
	for variant in _trunks:
		var kind: String = variant.split("_")[1]
		var mat: ShaderMaterial
		if kind == "birch":
			mat = _moss_mat("birch_bark", 0.4, 0.8, 0.5, -0.1, 0.95)
		elif kind == "dead":
			mat = _moss_mat("bark", 0.2, 0.2, 0.3, -0.2, 1.15)
		else:
			mat = _moss_mat("bark", 1.0, 0.8, 1.8, -0.15, 1.0)
		_multimesh_of(_mesh_of("res://assets/meshes/%s.glb" % variant), _trunks[variant], mat, "Trunks_" + variant)


func _sprite_cfg(name: String) -> Dictionary:
	if name.contains("_l"):
		var layer := int(name.substr(name.length() - 1))
		return {"sway": 0.035, "shadow": layer < 2, "glow": 0.1}
	if name.begins_with("shrub"):
		return {"sway": 0.03, "shadow": false, "glow": 0.05}
	if name.begins_with("fern"):
		return {"sway": 0.05, "shadow": false, "glow": 0.05}
	if name.begins_with("tall"):
		return {"sway": 0.12, "shadow": false, "glow": 0.08}
	return {"sway": 0.02, "shadow": false, "glow": 0.05}


func _sprite_tex(name: String) -> Texture2D:
	var p := SPRITE_DIR + name + ".png"
	if not FileAccess.file_exists(p):
		p = VEG_DIR + name + ".png"
	return HD2DMaterials.load_texture(p, false)


func _flush_sprites() -> void:
	var total := 0
	for name in _sprites:
		var cfg := _sprite_cfg(name)
		var tex := _sprite_tex(name)
		var sz := Vector2(tex.get_width(), tex.get_height()) / 32.0
		var mesh := QuadMesh.new()
		mesh.size = sz
		mesh.center_offset = Vector3(0, sz.y / 2.0, 0)
		var mat := ShaderMaterial.new()
		mat.shader = load("res://addons/hd2d/shaders/foliage.gdshader")
		mat.set_shader_parameter("albedo_tex", tex)
		mat.set_shader_parameter("sprite_h", sz.y)
		mat.set_shader_parameter("wind_strength", cfg["sway"])
		mat.set_shader_parameter("leaf_glow", cfg["glow"])
		mat.set_shader_parameter("occluder_fade", name.contains("_l"))        # la canopée entre la caméra et le héros se dissout
		mat.set_shader_parameter("fade_near_start", 3.0)
		mat.set_shader_parameter("fade_near_end", 6.0)
		var list: Array = _sprites[name]["t"]
		var cols: Array = _sprites[name]["c"]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for j in list.size():
			mm.set_instance_transform(j, list[j])
			mm.set_instance_color(j, cols[j])
		total += list.size()
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Veg_" + name
		mmi.multimesh = mm
		mmi.layers = 2
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cfg["shadow"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	print("sprites : ", total)


# ---------------------------------------------------------------- clairière de jeu

func _place(node: Node3D, x: float, z: float, yaw := 0.0) -> Node3D:
	node.position = Vector3(x, terrain.height_at(x, z), z)
	node.rotation_degrees.y = yaw
	add_child(node)
	return node


func _build_gameplay_props() -> void:
	var wood := HD2DMaterials.get_material("wood_planks")
	var cc := _clear_c
	# cercle de pierres moussues autour d'un foyer : l'espace de jeu est lisible
	var rmat := _moss_mat("cliff", 1.3, 0.5, 1.0, -0.05, 0.9)
	var ring: Array = []
	for i in 7:
		var a := TAU * i / 7.0 + 0.3
		var p := cc + Vector2(cos(a) * 2.2, sin(a) * 1.7)
		ring.append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * 0.75), Vector3(p.x, terrain.height_at(p.x, p.y) - 0.05, p.y)))
	_multimesh_of(_mesh_of("res://assets/meshes/rock_0.glb"), ring, rmat, "HearthRing")
	var lamp := HD2DProps.spawn("res://assets/meshes/lantern.glb", {"wood": wood, "glow": HD2DMaterials.glow(Color("ffc070"), 1.0)})
	_place(lamp, cc.x + 3.4, cc.y + 1.6)
	var o := OmniLight3D.new()
	o.omni_range = 7.0
	o.light_color = Color("ffbc6a")
	o.shadow_enabled = false
	o.position = Vector3(0, 1.75, 0)
	lamp.add_child(o)
	renderer.register_local_light(o, 2.8)
	var sign := HD2DProps.spawn("res://assets/meshes/signpost.glb", {"wood": wood})
	_place(sign, path_x(41.5) + 1.9, 41.5, 160.0)
	# feu de camp : lumière chaude locale
	var fire := OmniLight3D.new()
	fire.omni_range = 6.0
	fire.light_color = Color("ff9a48")
	fire.position = Vector3(cc.x, terrain.height_at(cc.x, cc.y) + 0.5, cc.y)
	add_child(fire)
	renderer.register_local_light(fire, 2.2)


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
	var sz := 47.0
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
	cam.profile = HD2DCameraProfile.new()
	cam.target = player
	cam.bounds = Rect2(path_x(36.0) - 8.0, 14.0, 16.0, 40.0)
	cam.zoom = 0.85
	cam.current = true
	add_child(cam)
	renderer.bind_camera(cam)
	renderer.apply_render()
	(player as Node).set("camera", cam)


func _motes(pos: Vector3, extents: Vector3, amount: int, size: float, color: Color, speed: float, node_name: String) -> void:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.amount = amount
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.visibility_aabb = AABB(Vector3(-W, -4, -D), Vector3(W * 2, 12, D * 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = extents
	pm.gravity = Vector3(0, -0.02, 0)
	pm.initial_velocity_min = speed * 0.4
	pm.initial_velocity_max = speed
	pm.direction = Vector3(0.3, 0.6, 0.2)
	pm.spread = 120.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.5
	pm.turbulence_noise_scale = 1.4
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
	q.size = Vector2(size, size)
	var qm := StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = color
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	q.material = qm
	p.draw_pass_1 = q
	p.position = pos
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


func _build_atmosphere() -> void:
	# poussières / pollen dans les rayons, spores vertes plus rares ; brume localisée dans la clairière et au fond
	_motes(Vector3(path_x(36.0), 2.0, 36.0), Vector3(12, 1.8, 14), 70, 0.05, Color("fff0b8"), 0.16, "Pollen")
	_motes(Vector3(path_x(28.0), 1.4, 26.0), Vector3(16, 1.2, 14), 22, 0.07, Color("b8e890"), 0.1, "Spores")
	for v in [[_clear_c.x, 1.6, _clear_c.y, Vector3(12, 5, 9), 0.04], [path_x(20.0), 2.0, 20.0, Vector3(18, 5, 10), 0.03], [path_x(8.0), 2.5, 8.0, Vector3(30, 6, 10), 0.05]]:
		var fv := FogVolume.new()
		fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
		fv.size = v[3]
		var fm := FogMaterial.new()
		fm.density = float(v[4])
		fm.albedo = Color("e8f4e0")
		fv.material = fm
		fv.position = Vector3(float(v[0]), float(v[1]), float(v[2]))
		add_child(fv)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_PAGEUP) or Input.is_key_pressed(KEY_EQUAL):
		cam.zoom_by(1.0 + delta)
	if Input.is_key_pressed(KEY_PAGEDOWN) or Input.is_key_pressed(KEY_MINUS):
		cam.zoom_by(1.0 - delta)
	if Input.is_key_pressed(KEY_1):
		renderer.set_lighting_preset("forest")
	if Input.is_key_pressed(KEY_2):
		renderer.set_lighting_preset("forest_golden")
	if Input.is_key_pressed(KEY_3):
		renderer.set_lighting_preset("forest_night")
