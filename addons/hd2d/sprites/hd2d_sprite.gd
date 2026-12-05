class_name HD2DSprite
extends Sprite3D
## Sprite de personnage dans le monde 3D : feuille de sprites (grille), billboard sur l'axe vertical, filtrage Nearest, alpha scissor,
## éclairage et ombres du moteur. Le point d'ancrage est le bas du personnage (les pieds), posé à l'origine du nœud.

@export var ppu := 32                         ## texels par unité du monde (convention globale)
@export var foot_px := 0                      ## lignes de pixels transparentes sous les pieds dans une cellule
@export var blob_shadow := true               ## ombre proxy (Decal) : stable, contrairement à l'ombre d'un billboard
@export var blob_radius := 0.42
@export var real_shadow := false              ## ombre projetée réelle du quad (incohérente de côté, désactivée par défaut)

var cell := Vector2i(32, 32)
var _shadow: Decal


func setup(tex: Texture2D, columns: int, rows: int) -> void:
	texture = tex
	hframes = columns
	vframes = rows
	cell = Vector2i(tex.get_width() / columns, tex.get_height() / rows)
	pixel_size = 1.0 / ppu
	centered = true
	offset = Vector2(0, cell.y / 2.0 - foot_px)
	billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	alpha_scissor_threshold = 0.5
	shaded = true
	double_sided = true
	var mat := ShaderMaterial.new()                 # matériau dédié : éclairage de sprite, plancher d'ambiance, liseré
	mat.shader = load("res://addons/hd2d/shaders/hd2d_sprite.gdshader")
	mat.set_shader_parameter("albedo_tex", tex)
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if real_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if blob_shadow and _shadow == null:
		_shadow = _make_blob()
		add_child(_shadow)


func set_cell(column: int, row: int) -> void:
	frame_coords = Vector2i(column, row)


func _make_blob() -> Decal:
	var d := Decal.new()
	d.size = Vector3(blob_radius * 2.0, 3.0, blob_radius * 2.0)
	d.position = Vector3(0, 0.1, 0)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.85))
	g.set_color(1, Color(0, 0, 0, 0.0))
	g.add_point(0.55, Color(0, 0, 0, 0.6))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	d.texture_albedo = t
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	d.cull_mask = 1                     # le sprite (calque 2) ne reçoit pas sa propre ombre
	return d
