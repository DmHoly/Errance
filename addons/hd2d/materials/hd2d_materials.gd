class_name HD2DMaterials
extends RefCounted
## Bibliothèque de matériaux pixel art. Charge les canaux produits par l'Asset Factory (assets/textures/<nom>/) et construit des
## StandardMaterial3D avec filtrage Nearest. Les textures sont lues directement depuis les PNG pour garantir un décodage sans compression
## (voir RENDERING.md, « import des textures »).

const TEX_ROOT := "res://assets/textures/"

static var _cache: Dictionary = {}
static var _textures: Dictionary = {}
static var _emissive: Array = []          # [{material, base_energy}]
static var mipmaps := true
static var pixels_per_unit := 32


static func load_texture(path: String, with_mipmaps := true) -> Texture2D:
	var key := "%s|%s" % [path, with_mipmaps]
	if _textures.has(key):
		return _textures[key]
	var tex: Texture2D = null
	var img := Image.new()
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(abs_path) and img.load(abs_path) == OK:
		if with_mipmaps:
			img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	elif ResourceLoader.exists(path):
		tex = load(path)
	else:
		push_error("HD2DMaterials: texture introuvable %s" % path)
	_textures[key] = tex
	return tex


static func world_size(name: String) -> float:
	var f := FileAccess.open(TEX_ROOT + name + "/material.json", FileAccess.READ)
	if f == null:
		return 1.0
	var d: Variant = JSON.parse_string(f.get_as_text())
	return float(d.get("world_size", 1.0)) if typeof(d) == TYPE_DICTIONARY else 1.0


## Matériau pixel art. options : triplanar (bool), vertex_color (bool), tint (Color), emission_energy (float), cull_disabled (bool).
static func get_material(name: String, options: Dictionary = {}) -> StandardMaterial3D:
	var key := name + "|" + JSON.stringify(options)
	if _cache.has(key):
		return _cache[key]
	var dir := TEX_ROOT + name + "/"
	var m := StandardMaterial3D.new()
	m.resource_name = name
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if mipmaps else BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.albedo_texture = load_texture(dir + "albedo.png", mipmaps)
	if options.has("tint"):
		m.albedo_color = options["tint"]
	var has := func(n: String) -> bool: return FileAccess.file_exists(ProjectSettings.globalize_path(dir + n))
	if has.call("normal.png"):
		m.normal_enabled = true
		m.normal_texture = load_texture(dir + "normal.png", mipmaps)
		m.normal_scale = options.get("normal_scale", 1.0)
	if has.call("roughness.png"):
		m.roughness_texture = load_texture(dir + "roughness.png", mipmaps)
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	if has.call("metallic.png"):
		m.metallic = 1.0
		m.metallic_texture = load_texture(dir + "metallic.png", mipmaps)
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	if has.call("emission.png"):
		m.emission_enabled = true
		m.emission_texture = load_texture(dir + "emission.png", mipmaps)
		m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
		var e: float = options.get("emission_energy", 1.0)
		m.emission_energy_multiplier = e
		_emissive.append({"material": m, "base": e})
	var s := 1.0 / maxf(world_size(name), 0.001)
	m.uv1_scale = Vector3(s, s, s)
	if options.get("triplanar", false):
		m.uv1_triplanar = true
		m.uv1_triplanar_sharpness = 4.0
	if options.get("vertex_color", false):
		m.vertex_color_use_as_albedo = true
	if options.get("cull_disabled", false):
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cache[key] = m
	return m


## Matériau émissif uni (fenêtres, lanternes). L'énergie suit le réglage d'ambiance via set_emission_boost().
static func glow(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var key := "glow|%s|%s" % [color.to_html(), energy]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = color.darkened(0.55)
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_emissive.append({"material": m, "base": energy})
	_cache[key] = m
	return m


static func set_emission_boost(boost: float) -> void:
	for e in _emissive:
		(e["material"] as StandardMaterial3D).emission_energy_multiplier = float(e["base"]) * boost
