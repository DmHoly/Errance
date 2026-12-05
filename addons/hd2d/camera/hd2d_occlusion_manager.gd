@tool
class_name HD2DOcclusionManager
extends Node
## Garantit la lisibilité du personnage : détecte ce qui s'interpose entre la caméra et lui, puis pilote la dissolution progressive de
## ces objets dans les shaders de végétation (uniformes globaux). Aucune disparition brutale :
##   - la détection est un faisceau de rayons (centre + couronne) lancés contre la couche « occulteurs » (troncs, couronnes) ;
##   - la force d'occultation (0..1) est lissée avec attaque rapide / relâchement lent, donc le fondu en entrée et en sortie est continu ;
##   - la position visée est elle aussi lissée : le « tube » transparent glisse avec le personnage au lieu de sauter ;
##   - les shaders (foliage, bark_moss) appliquent un fondu par distance au rayon, par hauteur et par position le long du rayon.
## Pour les besoins du jeu : `occluders` liste les nœuds actuellement interposés, et le signal `occlusion_changed` est émis aux bascules.

signal occlusion_changed(is_occluded: bool)

@export var enabled := true                                            ## faux : aucune dissolution (comparaisons, débogage)
@export var camera: Camera3D
@export var target: Node3D
@export_flags_3d_physics var occluder_mask := 8                       ## couche physique 4 par défaut
@export var focus_offset := Vector3(0, 0.9, 0)
@export var radius_inner := 2.4                                        ## en deçà : invisible
@export var radius_outer := 5.0                                        ## au-delà : opaque
@export var attack_time := 0.18
@export var release_time := 0.55
@export var follow_time := 0.10
@export var ring_radius := 1.0                                         ## rayon de la couronne de rayons autour de la cible

var strength := 0.0
var occluders: Array[Node3D] = []
var _focus := Vector3.ZERO
var _occluded := false
var _timer := 0.0


static var _globals_ready := false


static func ensure_globals() -> void:
	if _globals_ready:
		return
	_globals_ready = true
	var have := RenderingServer.global_shader_parameter_get_list()
	for spec in [["hd2d_camera_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3(0, 100, 0)], ["hd2d_focus_pos", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.ZERO],
			["hd2d_occ_strength", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0], ["hd2d_occ_radii", RenderingServer.GLOBAL_VAR_TYPE_VEC2, Vector2(2.4, 5.0)], ["hd2d_emission_boost", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 1.0]]:
		if not have.has(StringName(spec[0])):
			RenderingServer.global_shader_parameter_add(spec[0], spec[1], spec[2])


func _ready() -> void:
	ensure_globals()
	if target:
		_focus = target.global_position + focus_offset


func _physics_process(delta: float) -> void:
	if camera == null or target == null:
		return
	var want := target.global_position + focus_offset
	_focus = _focus.lerp(want, 1.0 - exp(-delta / maxf(follow_time, 0.001)))
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.05                                                  # 20 Hz suffisent : la force est lissée en dessous
		_detect()
	var rate := attack_time if _occluded else release_time
	var goal := 1.0 if (_occluded and enabled) else 0.0
	strength = move_toward(strength, goal, delta / maxf(rate, 0.001))
	RenderingServer.global_shader_parameter_set("hd2d_camera_pos", camera.global_position)
	RenderingServer.global_shader_parameter_set("hd2d_focus_pos", _focus)
	RenderingServer.global_shader_parameter_set("hd2d_occ_strength", smoothstep(0.0, 1.0, strength))
	RenderingServer.global_shader_parameter_set("hd2d_occ_radii", Vector2(radius_inner, radius_outer))


func _detect() -> void:
	var space := camera.get_world_3d().direct_space_state
	var from := camera.global_position
	var to := target.global_position + focus_offset
	var right := camera.global_transform.basis.x
	var up := camera.global_transform.basis.y
	var found: Array[Node3D] = []
	for i in 5:
		var off := Vector3.ZERO if i == 0 else (right * cos(i * TAU / 4.0) + up * sin(i * TAU / 4.0)) * ring_radius
		var q := PhysicsRayQueryParameters3D.create(from, to + off, occluder_mask)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var c: Node3D = hit["collider"]
			if not found.has(c):
				found.append(c)
	occluders = found
	var now := not found.is_empty()
	if now != _occluded:
		_occluded = now
		occlusion_changed.emit(now)
