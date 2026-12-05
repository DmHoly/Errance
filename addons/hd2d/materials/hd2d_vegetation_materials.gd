@tool
class_name HD2DVegetationMaterials
extends RefCounted
## Fabrique de matériaux de végétation avec choix de la méthode de transparence. Les shaders (foliage, bark_moss) sont des gabarits :
##   "scissor" : discard (rejet binaire) ; dissolution d'occultation par texel haché, collée à l'objet : nette, sans motif écran (défaut).
##   "bayer"   : discard avec trame Bayer 4x4 écran (ancienne méthode) : motif régulier visible, qui glisse avec la caméra.
##   "hash"    : alpha hash (bruit par pixel stable) : se lisse très bien avec TAA, grain visible sans TAA.
##   "a2c"     : alpha-to-coverage : la dissolution passe par la couverture MSAA (pas de motif écran), exige MSAA 3D actif.
##   "opaque"  : aucun test de visibilité d'occultation (le test alpha binaire des découpes reste) : le moins cher, pour tout ce qui n'a pas à se dissoudre.
## Le mode par défaut est lu dans le réglage de projet hd2d/vegetation_alpha_mode (ou surchargé par --alpha=).

const MODES := ["scissor", "bayer", "hash", "a2c", "opaque"]
static var _cache: Dictionary = {}


static func default_mode() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--alpha="):
			return a.substr(8)
	return str(ProjectSettings.get_setting("hd2d/vegetation_alpha_mode", "scissor"))


static func shader(name: String, mode: String) -> Shader:
	var key := name + ":" + mode
	if _cache.has(key):
		return _cache[key]
	var src := FileAccess.get_file_as_string("res://addons/hd2d/shaders/%s.gdshader" % name)
	var is_foliage := name == "foliage"
	var rm := ", alpha_to_coverage" if mode == "a2c" else ""
	var alpha := ""
	match mode:
		"scissor":
			# dissolution par texel : le seuil est haché sur la cellule de texture (sprite) ou la cellule 1/16 d'unité (géométrie) + une graine par instance.
			# Le motif est donc collé à l'objet (aucun glissement à l'écran quand la caméra bouge) et chaque « pixel » de feuille disparaît entier.
			if is_foliage:
				alpha = "if (fade < 1.0) { vec2 tp = floor(UV * vec2(textureSize(albedo_tex, 0))); if (fract(sin(dot(tp, vec2(12.9898, 78.233)) + seed) * 43758.5453) >= fade) discard; }"
			else:
				alpha = "if (fade < 1.0) { vec3 tp = floor(lpos * 16.0); if (fract(sin(dot(tp, vec3(12.9898, 78.233, 37.719)) + seed) * 43758.5453) >= fade) discard; }"
		"bayer":
			alpha = "if (fade < 1.0) { ivec2 bp = ivec2(FRAGCOORD.xy) & ivec2(3); float th = (float((bp.x * 5 + bp.y * 3 + (bp.x ^ bp.y) * 7) % 16) + 0.5) / 16.0; if (th >= fade) discard; }"
		"hash":
			alpha = "ALPHA = fade; ALPHA_HASH_SCALE = 1.0;"
		"a2c":
			alpha = "ALPHA = fade;"
		_:
			alpha = ""
	if is_foliage:
		alpha = "if (c.a < 0.5) discard;\n	" + alpha
		if mode == "opaque":
			alpha = "if (c.a < 0.5) discard;"
	src = src.replace("/*@RM*/", rm).replace("//@ALPHA", alpha)
	var sh := Shader.new()
	sh.code = src
	_cache[key] = sh
	return sh


static func foliage(tex: Texture2D, mode: String, params: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader("foliage", mode)
	m.set_shader_parameter("albedo_tex", tex)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


static func bark(tex: Texture2D, mode: String, params: Dictionary = {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader("bark_moss", mode)
	m.set_shader_parameter("albedo_tex", tex)
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m
