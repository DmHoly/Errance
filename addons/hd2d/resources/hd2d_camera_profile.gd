@tool
class_name HD2DCameraProfile
extends HD2DProfile
## Cadrage « diorama ». Angles en degrés, distances en unités du monde (1 unité = 32 texels).

@export var profile_name := "diorama"
@export var orthographic := false
@export_range(8.0, 90.0, 0.5) var fov := 28.0                    ## Camera3D.fov (vertical, perspective)
@export_range(5.0, 80.0, 0.5) var ortho_size := 13.0             ## Camera3D.size (hauteur visible, orthographique)
@export_range(5.0, 85.0, 0.5) var pitch_deg := 38.0              ## inclinaison par rapport à l'horizontale
@export_range(-180.0, 180.0, 0.5) var yaw_deg := 0.0
@export_range(3.0, 120.0, 0.1) var distance := 24.0
@export_range(0.1, 40.0, 0.1) var follow_speed := 6.0            ## vitesse d'amortissement du suivi (1/s)
@export var focus_offset := Vector3(0, 0.6, 0)                   ## point visé par rapport à la cible (au niveau du torse)
@export_range(0.3, 3.0, 0.01) var zoom_min := 0.6
@export_range(0.3, 3.0, 0.01) var zoom_max := 2.0
