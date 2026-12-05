class_name HD2DDebugPanel
extends CanvasLayer
## Panneau de debug (F1) pour régler le rendu en temps réel. Absent des captures finales : masqué par défaut.

var renderer: HD2DRenderer
var camera: HD2DCamera
var _box: VBoxContainer
var _labels: Dictionary = {}


func setup(r: HD2DRenderer, c: HD2DCamera) -> void:
	renderer = r
	camera = c
	layer = 50
	visible = false
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.1, 0.82)
	style.set_content_margin_all(10)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(330, 0)
	panel.add_child(_box)
	add_child(panel)
	var title := Label.new()
	title.text = "HD-2D debug  (F1 pour masquer)"
	_box.add_child(title)
	var rp := r.render_profile
	_slider("Heure", 0.0, 24.0, r.hour, func(v: float) -> void: r.use_cycle = true; r.set_hour(v))
	_slider("Bloom (intensité)", 0.0, 3.0, rp.glow_intensity, func(v: float) -> void: rp.glow_intensity = v; r.apply_render())
	_slider("Bloom (seuil)", 0.0, 3.0, rp.glow_hdr_threshold, func(v: float) -> void: rp.glow_hdr_threshold = v; r.apply_render())
	_slider("Profondeur de champ", 0.0, 1.0, rp.dof_amount, func(v: float) -> void: rp.dof_amount = v; r.apply_render())
	_slider("Brouillard", 0.0, 0.05, rp.fog_density, func(v: float) -> void: rp.fog_density = v; r.apply_render())
	_slider("Brouillard volumétrique", 0.0, 0.1, rp.volumetric_fog_density, func(v: float) -> void: rp.volumetric_fog_density = v; r.apply_render())
	_slider("Intensité lumineuse", 0.0, 3.0, r.light_multiplier, func(v: float) -> void: r.light_multiplier = v; r.apply_lighting())
	_slider("Exposition", 0.2, 3.0, rp.exposure, func(v: float) -> void: rp.exposure = v; r.apply_render())
	_slider("Inclinaison caméra", 10.0, 80.0, c.pitch_deg, func(v: float) -> void: c.pitch_deg = v)
	_slider("Distance caméra", 6.0, 60.0, c.distance, func(v: float) -> void: c.distance = v)
	var opt := OptionButton.new()
	opt.add_item("cycle jour/nuit")
	for id in HD2DLightingPresets.ids():
		opt.add_item(id)
	opt.item_selected.connect(func(i: int) -> void:
		if i == 0:
			r.use_cycle = true
			r.set_hour(r.hour)
		else:
			r.set_lighting_preset(opt.get_item_text(i)))
	_box.add_child(opt)


func _slider(title: String, lo: float, hi: float, value: float, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var lab := Label.new()
	lab.custom_minimum_size = Vector2(170, 0)
	lab.text = title
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 200.0
	s.value = value
	s.custom_minimum_size = Vector2(130, 0)
	s.value_changed.connect(on_change)
	row.add_child(lab)
	row.add_child(s)
	_box.add_child(row)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_F1:
		visible = not visible
