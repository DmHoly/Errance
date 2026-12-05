extends Node3D
## Scène de référence « hameau au bord du chemin » : relief organique (terrasses, talus, affleurements, mare), deux maisons avec jardin, puits,
## réserve de bois, mobilier, chemins secondaires qui suivent le relief, bosquets composés (bouleaux, chênes, saule, épicéas, arbre mort)
## et éléments d'avant-plan qui cadrent. Composée à la main ; la génération procédurale viendra après.

const W := 48
const D := 56
const RES := 2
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
var _kinds := PackedByteArray()
var _blocked: Array[Rect2] = []
var _sprites: Dictionary = {}
var _trees: Array[Vector3] = []                # x, z, rayon d'exclusion
var _wood: StandardMaterial3D
var _stone: StandardMaterial3D

# polylignes des chemins secondaires (terre) : (x, z)
const TRAIL_POND := [Vector2(26.0, 34.0), Vector2(21.0, 32.4), Vector2(18.2, 29.0), Vector2(16.8, 26.0)]
const TRAIL_CLIFF := [Vector2(24.2, 21.0), Vector2(19.5, 18.2), Vector2(16.0, 14.8), Vector2(14.0, 10.5)]
const TRAIL_EAST := [Vector2(32.6, 22.4), Vector2(37.0, 25.0), Vector2(40.4, 28.4)]


func _ready() -> void:
	_rng.seed = 42
	_nz.seed = 5
	_nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_nz.frequency = 0.11
	_build_renderer()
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


# ---------------------------------------------------------------- relief

func _n(x: float, z: float, f: float, off := 0.0) -> float:
	return _nz.get_noise_2d(x * f / 0.11 + off, z * f / 0.11 + off) * 0.5 + 0.5


func _ramp(d: float, w: float) -> float:
	return smoothstep(-w, w, d)


func path_x(z: float) -> float:
	var t := clampf((55.0 - z) / 34.0, 0.0, 1.0)
	return 24.0 + 4.5 * t + 2.6 * sin(t * 5.5) * (1.0 - 0.4 * t)


func _dist_to_poly(p: Vector2, poly: Array) -> float:
	var best := 1e9
	for i in poly.size() - 1:
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[i + 1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


func _terrain_h(x: float, z: float) -> float:
	var h := 1.0 + (_n(x, z, 0.07) - 0.5) * 0.55 + (_n(x, z, 0.22, 20.0) - 0.5) * 0.18
	h += 0.5 * (1.0 - smoothstep(18.0, 42.0, z))                       # le terrain monte doucement vers le hameau
	# terrasses du fond : falaises de raideur variable, avec une rampe douce où passe le sentier
	var trail_w := exp(-pow((x - 14.0) / 3.0, 2.0))
	var b1 := 13.5 + (_n(x, 0, 0.3) - 0.5) * 5.0
	var w1 := lerpf(0.55 + _n(x, 9, 0.35) * 0.9, 3.6, trail_w)
	var b2 := 6.0 + (_n(x, 40, 0.3) - 0.5) * 4.0
	var w2 := 0.6 + _n(x, 17, 0.35) * 0.8
	var rough := (_n(x, z, 0.3, 70.0) - 0.5)
	h += (1.7 + rough * 0.4) * _ramp(b1 - z, w1)
	h += (1.8 + rough * 0.5) * _ramp(b2 - z, w2)
	# crêtes latérales
	var l1 := 5.0 + (_n(70, z, 0.3) - 0.5) * 5.0
	var l2 := 1.6 + (_n(90, z, 0.3) - 0.5) * 3.0
	var r1 := W - 6.0 + (_n(30, z, 0.3) - 0.5) * 5.0
	var r2 := W - 2.6 + (_n(50, z, 0.3) - 0.5) * 3.0
	var sw := 0.7 + _n(z, 5, 0.3) * 0.9
	h += 1.6 * _ramp(l1 - x, sw) + 1.7 * _ramp(l2 - x, sw)
	h += 1.6 * _ramp(x - r1, sw) + 1.7 * _ramp(x - r2, sw)
	# affleurements rocheux : monticules à flancs raides
	for o in [[36.2, 31.0, 2.4, 1.5], [6.8, 27.5, 2.0, 1.3], [41.0, 38.0, 2.2, 1.4], [21.0, 13.8, 1.8, 1.0], [30.0, 11.0, 1.8, 1.2]]:
		var d: float = Vector2(x - float(o[0]), z - float(o[1])).length() / float(o[2])
		h += float(o[3]) * (1.0 - smoothstep(0.55, 1.0, d)) * (0.85 + 0.3 * _n(x, z, 0.4, 3.0))
	# mare : cuvette douce
	var dp := sqrt(pow((x - 12.0) / 5.6, 2.0) + pow((z - 33.0) / 3.7, 2.0))
	h -= 1.65 * (1.0 - smoothstep(0.15, 1.25, dp))
	# cours des maisons : replats
	h = lerpf(h, 1.62, 1.0 - smoothstep(3.6, 6.8, Vector2(x, z).distance_to(Vector2(28.5, 20.0))))
	h = lerpf(h, 1.4, 1.0 - smoothstep(2.6, 5.0, Vector2(x, z).distance_to(Vector2(16.6, 23.6))))
	return h


func _kind_at(cx: float, cz: float, h: float) -> int:
	if cz >= 21.5 and absf(cx - path_x(cz)) < 1.15 and h > 0.7:
		return K_COBBLE
	if cz >= 19.2 and cz < 22.4 and absf(cx - 28.5) < 1.7:
		return K_COBBLE
	var p := Vector2(cx, cz)
	if h < 0.62 and h > -1.0:
		return K_SAND
	if _dist_to_poly(p, TRAIL_POND) < 0.85 or _dist_to_poly(p, TRAIL_CLIFF) < 0.8 or _dist_to_poly(p, TRAIL_EAST) < 0.8:
		return K_DIRT
	if p.distance_to(Vector2(28.5, 20.0)) < 3.0 or p.distance_to(Vector2(16.6, 23.6)) < 2.3:
		return K_DIRT
	if Rect2(31.4, 16.6, 4.8, 3.6).has_point(p):                       # potager (terre retournée)
		return K_DIRT
	if _n(cx, cz, 0.22, 11.0) > 0.74:
		return K_DIRT
	if _n(cx, cz, 0.12, 31.0) > 0.64:
		return K_DRY
	return K_GRASS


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
			var k := _kind_at(x + 0.5, z + 0.5, _terrain_h(x + 0.5, z + 0.5))
			_kinds[z * W + x] = k
			img.set_pixel(x, z, Color(k / 255.0, 0, 0))
	var top := ShaderMaterial.new()
	top.shader = load("res://addons/hd2d/shaders/terrain_splat.gdshader")
	top.set_shader_parameter("kind_map", ImageTexture.create_from_image(img))
	top.set_shader_parameter("map_size", Vector2(W, D))
	var names := ["grass", "dirt", "sand", "cobble", "grass_dry"]
	for i in names.size():
		var dir := "res://assets/textures/%s/" % names[i]
		top.set_shader_parameter("alb%d" % i, HD2DMaterials.load_texture(dir + "albedo.png", true))
		top.set_shader_parameter("nrm%d" % i, HD2DMaterials.load_texture(dir + "normal.png", true))
	top.set_shader_parameter("alb5", HD2DMaterials.load_texture("res://assets/textures/cliff/albedo.png", true))
	top.set_shader_parameter("uv_scale", Vector4(1.0 / HD2DMaterials.world_size("grass"), 1.0 / HD2DMaterials.world_size("dirt"),
			1.0 / HD2DMaterials.world_size("sand"), 1.0 / HD2DMaterials.world_size("cobble")))
	top.set_shader_parameter("uv_scale4", 1.0 / HD2DMaterials.world_size("grass_dry"))
	top.set_shader_parameter("uv_scale5", 1.0 / HD2DMaterials.world_size("cliff"))
	terrain = HD2DTerrain.new()
	terrain.name = "Terrain"
	terrain.material = top
	terrain.setup(W, D, RES, hs)
	add_child(terrain)
	terrain.build()
	_wood = HD2DMaterials.get_material("wood_planks")
	_stone = HD2DMaterials.get_material("cobble")


func kind_cell(x: int, z: int) -> int:
	return _kinds[clampi(z, 0, D - 1) * W + clampi(x, 0, W - 1)]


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


# ---------------------------------------------------------------- architecture, mobilier, rochers

func _place(node: Node3D, x: float, z: float, yaw := 0.0, y_extra := 0.0) -> Node3D:
	node.position = Vector3(x, terrain.height_at(x, z) + y_extra, z)
	node.rotation_degrees.y = yaw
	add_child(node)
	return node


func _block(x: float, z: float, hw: float, hd: float) -> void:
	_blocked.append(Rect2(x - hw, z - hd, hw * 2.0, hd * 2.0))


func _house(id: String, roof: String, x: float, z: float, size: Vector2, yaw := 0.0) -> void:
	var mats := {
		"base": _stone, "walls": HD2DMaterials.get_material("plaster_timber"),
		"roof": HD2DMaterials.get_material(roof, {"cull_disabled": true}), "wood": _wood,
		"glow": HD2DMaterials.glow(Color("ffa84a"), 0.8),
	}
	var h := HD2DProps.spawn("res://assets/meshes/%s.glb" % id, mats)
	h.scale = Vector3.ONE * HOUSE_SCALE
	_place(h, x, z, yaw)
	HD2DProps.add_box_collision(h, Vector3(size.x, 2.6, size.y), Vector3(0, 1.3, 0))
	_block(x, z, size.x * HOUSE_SCALE / 2 + 0.7, size.y * HOUSE_SCALE / 2 + 0.7)
	var l := OmniLight3D.new()
	l.omni_range = 4.5
	l.light_color = Color("ffb060")
	l.position = h.position + h.transform.basis * Vector3(0, 1.0, (size.y / 2 + 0.6) * HOUSE_SCALE)
	add_child(l)
	renderer.register_local_light(l, 2.0)


func _prop(file: String, mats: Dictionary, x: float, z: float, yaw := 0.0, s := 1.0, collide := 0.0) -> Node3D:
	var o := HD2DProps.spawn("res://assets/meshes/%s.glb" % file, mats)
	o.scale = Vector3.ONE * s
	_place(o, x, z, yaw)
	if collide > 0.0:
		HD2DProps.add_cylinder_collision(o, collide, 1.0)
	_block(x, z, maxf(collide, 0.35) * s + 0.1, maxf(collide, 0.35) * s + 0.1)
	return o


func _fence_run(a: Vector2, b: Vector2) -> void:
	var dir := b - a
	var n := int(ceil(dir.length() / 2.0))
	var yaw := rad_to_deg(atan2(-dir.y, dir.x))
	for i in n:
		var p := a + dir * ((i + 0.5) / n)
		var o := HD2DProps.spawn("res://assets/meshes/fence.glb", {"wood": _wood})
		o.scale = Vector3(dir.length() / n / 2.0, 1.0, 1.0)
		_place(o, p.x, p.y, yaw)
		_blocked.append(Rect2(p.x - 0.5, p.y - 0.5, 1.0, 1.0))


func _lantern(x: float, z: float) -> void:
	var l := HD2DProps.spawn("res://assets/meshes/lantern.glb", {"wood": _wood, "glow": HD2DMaterials.glow(Color("ffc070"), 1.0)})
	_place(l, x, z)
	var o := OmniLight3D.new()
	o.omni_range = 6.0
	o.light_color = Color("ffbc6a")
	o.shadow_enabled = false                          # la lanterne contient la lampe : ses plaques bloqueraient la lumière en carrés d'ombre
	o.position = Vector3(0, 1.75, 0)
	l.add_child(o)
	renderer.register_local_light(o, 2.6)
	_block(x, z, 0.3, 0.3)


func _rock(i: int, x: float, z: float, s := 1.0) -> void:
	var r := HD2DProps.spawn("res://assets/meshes/rock_%d.glb" % i, {"rock": HD2DMaterials.get_material("cliff", {"triplanar": true})})
	r.scale = Vector3.ONE * s
	_place(r, x, z, _rng.randf_range(0, 360), -0.06)
	HD2DProps.add_cylinder_collision(r, 0.45 * s, 0.6 * s)
	_block(x, z, 0.65 * s, 0.65 * s)


func _build_architecture() -> void:
	_house("house_a", "roof_teal", 28.5, 17.6, Vector2(4.4, 3.0))
	_house("house_b", "roof_terracotta", 16.6, 22.0, Vector2(3.4, 3.0), -14.0)
	# --- ferme (maison A) : tonneaux, caisses, réserve de bois, billot, banc, potager clos
	_prop("barrel", {"wood": _wood, "base": _stone}, 31.3, 19.7, 15.0)
	_prop("barrel", {"wood": _wood, "base": _stone}, 31.95, 20.35, 80.0)
	_prop("crate", {"wood": _wood, "base": _stone}, 25.5, 19.8, 20.0)
	_prop("crate", {"wood": _wood, "base": _stone}, 25.15, 20.55, -25.0, 0.85)
	_prop("woodpile", {"logs": HD2DMaterials.get_material("bark", {"triplanar": true}), "wood": _wood, "roof": HD2DMaterials.get_material("roof_terracotta", {"cull_disabled": true})}, 24.2, 17.4, 90.0)
	_prop("bench", {"wood": _wood}, 32.6, 21.6, 180.0)
	_fence_run(Vector2(31.0, 16.0), Vector2(36.8, 16.0))
	_fence_run(Vector2(36.8, 16.0), Vector2(36.8, 20.6))
	_fence_run(Vector2(36.8, 20.6), Vector2(31.0, 20.6))
	# clôture de la cour, avec une trouée pour le chemin
	_fence_run(Vector2(21.4, 23.9), Vector2(25.2, 23.9))
	_fence_run(Vector2(29.0, 23.9), Vector2(34.4, 23.9))
	# --- cour commune : puits, table et tabourets, panneau au carrefour
	_prop("well", {"base": _stone, "wood": _wood, "roof": HD2DMaterials.get_material("roof_teal", {"cull_disabled": true})}, 22.6, 20.4, 0.0, 1.0, 0.7)
	_prop("table", {"wood": _wood, "top": _wood}, 19.0, 26.8, 0.0, 1.0, 0.5)
	_prop("signpost", {"wood": _wood}, path_x(33.5) - 1.9, 33.6, 14.0, 1.0, 0.15)
	# maison B : clôture et caisses
	_fence_run(Vector2(13.4, 25.4), Vector2(18.0, 25.9))
	_prop("crate", {"wood": _wood, "base": _stone}, 14.6, 21.2, 40.0)
	_prop("barrel", {"wood": _wood, "base": _stone}, 18.7, 21.6, 0.0)
	# --- lanternes le long des chemins
	_lantern(path_x(40.0) - 1.9, 40.0)
	_lantern(path_x(30.0) + 1.9, 30.0)
	_lantern(path_x(24.5) - 1.9, 24.5)
	# --- rochers : au pied des affleurements, sur les berges, au bord des talus
	for r in [[34.4, 33.0, 0.8, 1], [37.6, 29.6, 0.9, 3], [8.0, 25.8, 0.8, 0], [5.6, 29.2, 0.7, 2], [40.2, 36.0, 0.8, 1], [42.6, 39.6, 0.7, 3], [19.2, 14.6, 0.9, 2], [22.0, 12.6, 0.7, 0],
			[10.0, 36.6, 0.7, 1], [15.6, 35.6, 0.6, 2], [9.2, 29.4, 0.6, 3], [29.0, 9.6, 0.8, 1], [32.0, 12.0, 0.7, 3]]:
		_rock(r[3], r[0], r[1], r[2])
	# cristaux émissifs sur la berge est de la mare
	var cr := HD2DProps.spawn("res://assets/meshes/crystal_a.glb", {"crystal": HD2DMaterials.get_material("crystal", {"emission_energy": 3.0, "triplanar": true})})
	_place(cr, 17.4, 35.0, 30.0)
	var cl := OmniLight3D.new()
	cl.omni_range = 5.0
	cl.light_color = Color("8a70ff")
	cl.position = Vector3(0, 0.7, 0)
	cr.add_child(cl)
	renderer.register_local_light(cl, 2.6)
	_block(17.4, 35.0, 1.0, 1.0)


# ---------------------------------------------------------------- végétation : bosquets composés puis remplissage organique

func _free(x: float, z: float, margin := 0.0, max_slope := 0.4) -> bool:
	if x < 0.8 or z < 0.8 or x > W - 0.8 or z > D - 0.8:
		return false
	if terrain.height_at(x, z) < 0.7 or terrain.slope_at(x, z) > max_slope:
		return false
	var k := kind_cell(floori(x), floori(z))
	if k == K_COBBLE or k == K_SAND or k == K_DIRT:
		return false
	for r in _blocked:
		if r.grow(margin).has_point(Vector2(x, z)):
			return false
	return true


func _add(name: String, x: float, z: float, s := 1.0) -> void:
	if not _sprites.has(name):
		_sprites[name] = []
	_sprites[name].append(Transform3D(Basis().scaled(Vector3.ONE * s), Vector3(x, terrain.height_at(x, z) - 0.05, z)))


func _tree(name: String, x: float, z: float, s: float, radius: float) -> void:
	_add(name, x, z, s)
	_trees.append(Vector3(x, z, radius))
	_blocked.append(Rect2(x - 0.35, z - 0.3, 0.7, 0.6))


func _tree_ok(x: float, z: float, radius: float, margin := 0.9) -> bool:
	if not _free(x, z, margin, 0.5):
		return false
	for t in _trees:
		var r := t.z + radius
		if Vector2(t.x - x, t.y - z).length_squared() < r * r:
			return false
	return true


func _undergrowth(x: float, z: float, count: int, kinds: Array) -> void:
	for i in count:
		var a := _rng.randf_range(0.0, TAU)
		var px := x + cos(a) * _rng.randf_range(0.7, 1.9)
		var pz := z + sin(a) * _rng.randf_range(0.5, 1.4)
		if _free(px, pz, 0.15, 0.5):
			_add(kinds[_rng.randi() % kinds.size()], px, pz, _rng.randf_range(0.85, 1.25))


func _grove(cx: float, cz: float, radius: float, species: Array, count: int, under: Array) -> void:
	for i in count * 6:
		if count <= 0:
			break
		var a := _rng.randf_range(0.0, TAU)
		var r := radius * sqrt(_rng.randf())
		var x := cx + cos(a) * r
		var z := cz + sin(a) * r * 0.8
		var sp: String = species[_rng.randi() % species.size()]
		var rad := 1.6 if sp.begins_with("birch") else (1.3 if sp.begins_with("spruce") else 2.4)
		if not _tree_ok(x, z, rad):
			continue
		_tree(sp, x, z, _rng.randf_range(0.85, 1.15), rad)
		_undergrowth(x, z, _rng.randi_range(2, 4), under)
		count -= 1


func _build_vegetation() -> void:
	# --- éléments d'avant-plan qui cadrent la scène
	_tree("oak_1", 18.0, 41.6, 1.3, 2.6)
	_tree("oak_0", 36.4, 40.4, 1.35, 2.6)
	_tree("birch_1", 38.2, 43.6, 1.15, 1.2)
	_undergrowth(18.0, 41.6, 4, ["berry_0", "fern_0", "bush_1", "mushroom_0", "fern_1"])
	_undergrowth(36.4, 40.4, 4, ["bush_0", "fern_1", "mushroom_0", "flower_1"])
	for b in [[20.6, 44.2, "bush_2"], [33.2, 43.0, "berry_0"], [15.4, 44.0, "fern_0"], [39.6, 46.0, "fern_1"], [24.0, 47.0, "bush_0"]]:
		_add(b[2], b[0], b[1], _rng.randf_range(1.2, 1.5))
	# --- bosquets composés
	_grove(8.0, 22.0, 4.2, ["birch_0", "birch_1", "birch_2", "birch_0"], 6, ["fern_0", "fern_1", "mushroom_0", "flower_2", "tall_1"])      # bouleaux de l'ouest
	_grove(36.5, 25.0, 3.6, ["oak_2", "birch_2", "oak_0"], 3, ["berry_0", "bush_1", "flower_3", "fern_0"])                                   # chênes de l'est
	_grove(20.5, 29.0, 2.4, ["birch_1", "birch_0"], 2, ["flower_0", "flower_1", "tall_0"])                                                   # bouleaux de la mare
	_tree("willow_0", 7.0, 33.0, 1.15, 3.0)                                                                                                   # saule au bord de l'eau
	_undergrowth(7.0, 33.0, 4, ["fern_0", "tall_0", "tall_1", "mushroom_0"])
	_tree("dead_0", 36.2, 30.6, 1.1, 1.4)                                                                                                     # arbre mort sur l'affleurement
	_tree("dead_1", 6.8, 27.4, 1.0, 1.4)
	for s in [[24.6, 21.3], [23.4, 18.9]]:
		_add("stump_0", s[0], s[1], 1.0)
	# --- remplissage organique : épicéas sur les hauteurs, mélange feuillus ailleurs, bruit pour les clairières
	for i in 9000:
		var x := _rng.randf_range(0.8, W - 0.8)
		var z := _rng.randf_range(0.8, 46.0)
		var h := terrain.height_at(x, z)
		var density := 0.0
		var high := h >= 2.3
		if high:
			density = 0.9
		elif z < 22.0 and (x < 8.0 or x > 40.0):
			density = 0.75
		else:
			density = clampf((_n(x, z, 0.09, 3.0) - 0.32) * 2.2, 0.0, 0.7)
		if z > 24.0 and absf(x - path_x(z)) < 4.4:
			density = 0.0
		if Vector2(x, z).distance_to(Vector2(28.5, 20.0)) < 5.6 or Vector2(x, z).distance_to(Vector2(16.6, 23.6)) < 4.0:
			density = 0.0
		if _rng.randf() > density:
			continue
		var species := ""
		var rad := 2.0
		if high or (z < 22.0 and _n(x, z, 0.1, 40.0) > 0.45):
			species = "spruce_%d" % _rng.randi_range(0, 2)
			rad = 1.35
		else:
			var q := _n(x, z, 0.12, 60.0)
			if q < 0.35:
				species = "birch_%d" % _rng.randi_range(0, 2)
				rad = 1.5
			else:
				species = "oak_%d" % [0, 0, 1, 1, 2, 3][_rng.randi_range(0, 5)]
				rad = 2.5
		if not _tree_ok(x, z, rad, 1.0):
			continue
		_tree(species, x, z, _rng.randf_range(0.85, 1.2), rad)
		if _rng.randf() < 0.6:
			_undergrowth(x, z, _rng.randi_range(1, 3), ["fern_0", "fern_1", "bush_0", "bush_1", "mushroom_0", "tall_1"])
	# --- roseaux le long de la mare
	for i in 900:
		var x := _rng.randf_range(3.0, 22.0)
		var z := _rng.randf_range(26.0, 40.0)
		var h := terrain.height_at(x, z)
		if h > 0.05 and h < 0.55 and _rng.randf() < 0.5:
			_add("reeds_%d" % _rng.randi_range(0, 1), x, z, _rng.randf_range(0.8, 1.2))
	# --- potager : rangées de légumes
	for row in 3:
		for c in 2:
			_add("crops_%d" % ((row + c) % 2), 32.4 + c * 2.2, 17.2 + row * 1.05, 0.95)
	# --- herbes, fleurs et champignons : dérives organiques pilotées par le bruit
	for z in D:
		for x in W:
			var k := kind_cell(x, z)
			if (k != K_GRASS and k != K_DRY) or terrain.height_at(x + 0.5, z + 0.5) < 0.7:
				continue
			var clump := _n(x, z, 0.35, 50.0)
			for i in int(round(maxf(0.0, (clump - 0.5) * 7.0))):
				var px := x + _rng.randf()
				var pz := z + _rng.randf()
				if _free(px, pz, 0.2, 0.45):
					_add("tall_%d" % _rng.randi_range(0, 1), px, pz, _rng.randf_range(0.8, 1.2))
			if _n(x, z, 0.3, 90.0) > 0.66 and _rng.randf() < 0.6:
				var fx := x + _rng.randf()
				var fz := z + _rng.randf()
				if _free(fx, fz, 0.2, 0.45):
					_add("flower_%d" % (int(_n(x, z, 0.08, 9.0) * 4.0) % 4), fx, fz, _rng.randf_range(0.8, 1.15))
			if _rng.randf() < 0.01 and _free(x + 0.5, z + 0.5, 0.2, 0.45):
				_add("mushroom_0", x + 0.5, z + 0.5, 1.0)


func _sprite_cfg(name: String) -> Dictionary:
	for p in ["oak", "birch", "willow", "spruce", "dead"]:
		if name.begins_with(p):
			return {"sway": 0.02 if p != "dead" else 0.0, "shadow": true}
	if name.begins_with("bush") or name.begins_with("berry") or name.begins_with("stump"):
		return {"sway": 0.03, "shadow": true}
	if name.begins_with("tall") or name.begins_with("reeds"):
		return {"sway": 0.12, "shadow": false}
	if name.begins_with("mushroom") or name.begins_with("crops"):
		return {"sway": 0.0, "shadow": false}
	return {"sway": 0.06, "shadow": false}


func _flush_sprites() -> void:
	for name in _sprites:
		var cfg := _sprite_cfg(name)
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
	sp.setup(HD2DMaterials.load_texture("res://assets/characters/hero/sheet4x4_red.png", false), 4, 4)
	player.add_child(sp)
	var an := HD2DSpriteAnimator.new()
	an.name = "Animator"
	an.sprite = sp
	player.add_child(an)
	player.position = Vector3(path_x(40.0), terrain.height_at(path_x(40.0), 40.0) + 0.3, 40.0)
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
