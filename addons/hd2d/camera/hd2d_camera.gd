class_name HD2DCamera
extends Camera3D
## Caméra « diorama » : perspective à FOV réduit (ou orthographique), inclinaison fixe, suivi amorti, zoom, limites,
## transitions de profil et profondeur de champ calée sur la cible (le personnage reste net).

@export var profile: HD2DCameraProfile
@export var target: Node3D
@export var bounds := Rect2()                       ## limites du point de visée dans le plan XZ ; Rect2() = illimité
@export var dof_follows_target := true

var pitch_deg := 38.0
var yaw_deg := 0.0
var distance := 24.0
var fov_deg := 28.0
var ortho_size := 13.0
var zoom := 1.0:
	set(v):
		zoom = clampf(v, profile.zoom_min if profile else 0.3, profile.zoom_max if profile else 3.0)

var _focus := Vector3.ZERO
var _render_profile: HD2DRenderProfile
var _tween: Tween


func _ready() -> void:
	if profile == null:
		profile = HD2DCameraProfile.new()
	if attributes == null:
		attributes = CameraAttributesPractical.new()
	apply_profile(profile)
	if target:
		_focus = target.global_position + profile.focus_offset
	_update(0.0, true)


func apply_profile(p: HD2DCameraProfile) -> void:
	profile = p
	pitch_deg = p.pitch_deg
	yaw_deg = p.yaw_deg
	distance = p.distance
	fov_deg = p.fov
	ortho_size = p.ortho_size
	projection = PROJECTION_ORTHOGONAL if p.orthographic else PROJECTION_PERSPECTIVE


## Transition animée vers un autre profil (angle, distance, FOV).
func transition_to(p: HD2DCameraProfile, duration := 1.2) -> void:
	if _tween:
		_tween.kill()
	profile = p
	projection = PROJECTION_ORTHOGONAL if p.orthographic else PROJECTION_PERSPECTIVE
	_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(self, "pitch_deg", p.pitch_deg, duration)
	_tween.tween_property(self, "yaw_deg", p.yaw_deg, duration)
	_tween.tween_property(self, "distance", p.distance, duration)
	_tween.tween_property(self, "fov_deg", p.fov, duration)
	_tween.tween_property(self, "ortho_size", p.ortho_size, duration)


func set_render_profile(rp: HD2DRenderProfile) -> void:
	_render_profile = rp


func _process(delta: float) -> void:
	_update(delta, false)


func _update(delta: float, snap: bool) -> void:
	if target:
		var want := target.global_position + profile.focus_offset
		var k := 1.0 if snap else 1.0 - exp(-profile.follow_speed * delta)
		_focus = _focus.lerp(want, k)
	if bounds.has_area():
		_focus.x = clampf(_focus.x, bounds.position.x, bounds.end.x)
		_focus.z = clampf(_focus.z, bounds.position.y, bounds.end.y)
	rotation_degrees = Vector3(-pitch_deg, yaw_deg, 0.0)
	var dist := distance if projection == PROJECTION_ORTHOGONAL else distance / zoom
	global_position = _focus + global_transform.basis.z * dist
	if projection == PROJECTION_ORTHOGONAL:
		size = ortho_size / zoom
	else:
		fov = fov_deg
	if not has_meta("occlusion_managed"):             # sans HD2DOcclusionManager, la caméra publie seule ses positions
		RenderingServer.global_shader_parameter_set("hd2d_camera_pos", global_position)
		RenderingServer.global_shader_parameter_set("hd2d_focus_pos", _focus)
	if dof_follows_target:
		_update_dof(dist)


func _update_dof(focus_dist: float) -> void:
	var a := attributes as CameraAttributesPractical
	if a == null or _render_profile == null:
		return
	var rp := _render_profile
	a.dof_blur_far_enabled = rp.dof_enabled
	a.dof_blur_near_enabled = rp.dof_enabled
	a.dof_blur_amount = rp.dof_amount
	a.dof_blur_far_distance = focus_dist * rp.dof_far_start
	a.dof_blur_far_transition = maxf(focus_dist * rp.dof_far_transition, 0.01)
	a.dof_blur_near_distance = focus_dist * rp.dof_near_end
	a.dof_blur_near_transition = maxf(focus_dist * rp.dof_near_transition, 0.01)


func zoom_by(factor: float) -> void:
	zoom *= factor


## Direction « écran » : vecteurs sol (XZ) avant/droite alignés sur la vue, pour déplacer un personnage relativement à la caméra.
func ground_forward() -> Vector3:
	var f := -global_transform.basis.z
	f.y = 0.0
	return f.normalized()


func ground_right() -> Vector3:
	var r := global_transform.basis.x
	r.y = 0.0
	return r.normalized()
