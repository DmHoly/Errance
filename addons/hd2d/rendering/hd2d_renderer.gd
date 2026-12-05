class_name HD2DRenderer
extends Node
## Gestionnaire centralisé du rendu : possède WorldEnvironment, le soleil/la lune et le vignettage, et applique les profils.
## Tout passe par des propriétés natives de Godot (Environment, CameraAttributesPractical, DirectionalLight3D).

signal profiles_changed

@export var render_profile: HD2DRenderProfile
@export var lighting_profile: HD2DLightingProfile

var environment: Environment
var world_environment: WorldEnvironment
var sun: DirectionalLight3D
var camera: HD2DCamera
var hour := 11.0
var use_cycle := true                 ## si vrai, l'éclairage suit l'heure ; sinon lighting_profile est appliqué tel quel
var light_multiplier := 1.0           ## réglage global d'intensité (debug) appliqué au soleil et aux lumières locales

var _sky_mat: ProceduralSkyMaterial
var _vignette: ColorRect
var _preset_cache: Dictionary = {}
var _locals: Array[Light3D] = []


func _ready() -> void:
	if render_profile == null:
		render_profile = HD2DRenderProfile.new()
	if lighting_profile == null:
		lighting_profile = HD2DLightingPresets.make("day")
	_build_nodes()
	apply()


func _build_nodes() -> void:
	if not RenderingServer.global_shader_parameter_get_list().has(&"hd2d_camera_pos"):
		RenderingServer.global_shader_parameter_add("hd2d_camera_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(0, 100, 0))
	if not RenderingServer.global_shader_parameter_get_list().has(&"hd2d_focus_pos"):
		RenderingServer.global_shader_parameter_add("hd2d_focus_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO)
	environment = Environment.new()
	_sky_mat = ProceduralSkyMaterial.new()
	_sky_mat.sky_curve = 0.12
	_sky_mat.ground_curve = 0.05
	_sky_mat.sun_angle_max = 25.0
	var sky := Sky.new()
	sky.sky_material = _sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_sky_affect = 0.0                  # le ciel garde ses propres couleurs ; le brouillard ne teinte que le décor
	environment.volumetric_fog_sky_affect = 0.0
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 90.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.6
	add_child(sun)

	var layer := CanvasLayer.new()
	layer.name = "Vignette"
	layer.layer = 5
	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://addons/hd2d/shaders/vignette.gdshader")
	_vignette.material = mat
	layer.add_child(_vignette)
	add_child(layer)


func bind_camera(cam: HD2DCamera) -> void:
	camera = cam
	cam.set_render_profile(render_profile)


## Les lumières locales (lanternes, torches) s'enregistrent pour que leur intensité suive l'ambiance (nuit : allumées).
func register_local_light(l: Light3D, base_energy: float) -> void:
	l.set_meta("hd2d_base_energy", base_energy)
	_locals.append(l)


func set_hour(h: float) -> void:
	hour = fposmod(h, 24.0)
	if use_cycle:
		lighting_profile = HD2DLightingPresets.at_hour(hour, _preset_cache)
		apply_lighting()


func set_lighting_preset(id: String) -> void:
	use_cycle = false
	lighting_profile = HD2DLightingPresets.make(id)
	apply_lighting()


func apply() -> void:
	apply_render()
	apply_lighting()
	profiles_changed.emit()


func apply_render() -> void:
	var r := render_profile
	var e := environment
	e.glow_enabled = r.glow_enabled
	e.glow_intensity = r.glow_intensity
	e.glow_bloom = r.glow_bloom
	e.glow_hdr_threshold = r.glow_hdr_threshold
	e.glow_hdr_scale = r.glow_hdr_scale
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	e.ssao_enabled = r.ssao_enabled
	e.ssao_radius = r.ssao_radius
	e.ssao_intensity = r.ssao_intensity
	e.fog_enabled = r.fog_enabled
	e.fog_density = r.fog_density
	e.fog_aerial_perspective = r.fog_aerial_perspective
	e.volumetric_fog_enabled = r.volumetric_fog_enabled
	e.volumetric_fog_anisotropy = r.volumetric_fog_anisotropy
	e.volumetric_fog_length = r.volumetric_fog_length
	e.tonemap_mode = r.tonemap_mode as Environment.ToneMapper
	e.tonemap_exposure = r.exposure
	e.adjustment_enabled = true
	e.adjustment_contrast = r.contrast
	e.adjustment_saturation = r.saturation
	(_vignette.material as ShaderMaterial).set_shader_parameter("intensity", r.vignette)
	if camera:
		camera.set_render_profile(r)
	apply_lighting()


func apply_lighting() -> void:
	var l := lighting_profile
	var e := environment
	sun.light_color = l.sun_color
	sun.light_energy = l.sun_energy * light_multiplier
	sun.visible = l.sun_energy > 0.001
	sun.rotation_degrees = Vector3(-l.sun_elevation_deg, l.sun_azimuth_deg, 0.0)
	sun.shadow_enabled = l.sun_shadows
	sun.shadow_opacity = l.shadow_opacity
	sun.light_volumetric_fog_energy = l.sun_volumetric_energy
	e.ambient_light_color = l.ambient_color
	e.ambient_light_energy = l.ambient_energy
	e.fog_light_color = l.fog_color
	e.volumetric_fog_albedo = l.volumetric_albedo
	e.volumetric_fog_density = render_profile.volumetric_fog_density * l.volumetric_fog_energy
	_sky_mat.sky_top_color = l.sky_top
	_sky_mat.sky_horizon_color = l.sky_horizon
	_sky_mat.ground_horizon_color = l.sky_horizon.darkened(0.15)
	_sky_mat.ground_bottom_color = l.sky_top.darkened(0.3)
	for light in _locals:
		if is_instance_valid(light):
			light.light_energy = float(light.get_meta("hd2d_base_energy")) * l.local_lights * light_multiplier
			light.visible = light.light_energy > 0.01
	HD2DMaterials.set_emission_boost(l.emission_boost)
