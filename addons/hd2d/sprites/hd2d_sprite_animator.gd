class_name HD2DSpriteAnimator
extends Node
## Animation de feuille de sprites 4 directions : une ligne par direction (bas, gauche, droite, haut), N colonnes de marche en boucle.
## Les directions sont exprimées dans l'espace écran : « bas » = vers la caméra.

@export var sprite: HD2DSprite
@export var rows := {"down": 0, "left": 1, "right": 2, "up": 3}
@export var walk_frames: PackedInt32Array = [0, 1, 2, 1]
@export var idle_frame := 1
@export var fps := 9.0

var facing := "down"
var _t := 0.0


## screen_dir : direction de déplacement en coordonnées écran (x droite, y bas). Renvoie la direction utilisée.
func update_animation(screen_dir: Vector2, moving: bool, delta: float) -> void:
	if moving and screen_dir.length() > 0.1:
		if absf(screen_dir.x) > absf(screen_dir.y):
			facing = "right" if screen_dir.x > 0 else "left"
		else:
			facing = "down" if screen_dir.y > 0 else "up"
		_t += delta * fps
	else:
		_t = 0.0
	var col := idle_frame if not moving else walk_frames[int(_t) % walk_frames.size()]
	sprite.set_cell(col, rows[facing])
