extends CharacterBody3D
## Personnage de démonstration : déplacement dans l'espace 3D relatif à la caméra (clavier ZQSD/WASD/flèches et manette).
## Logique de gameplay volontairement hors du framework (addons/hd2d).

const SPEED := 4.2
const GRAVITY := 24.0

@export var camera: HD2DCamera
@onready var sprite: HD2DSprite = $Sprite
@onready var animator: HD2DSpriteAnimator = $Animator


func _physics_process(delta: float) -> void:
	var raw := Vector2(
		Input.get_axis("ui_left", "ui_right") + _key(KEY_D) - maxf(_key(KEY_A), _key(KEY_Q)),
		Input.get_axis("ui_up", "ui_down") + _key(KEY_S) - maxf(_key(KEY_W), _key(KEY_Z)))
	var pad := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if pad.length() > 0.3:
		raw += pad
	raw = raw.limit_length(1.0)
	var dir := Vector3.ZERO
	if camera:
		dir = camera.ground_right() * raw.x + camera.ground_forward() * -raw.y
	velocity.x = dir.x * SPEED
	velocity.z = dir.z * SPEED
	velocity.y = velocity.y - GRAVITY * delta if not is_on_floor() else -1.0
	move_and_slide()
	animator.update_animation(raw, raw.length() > 0.1, delta)


func _key(k: Key) -> float:
	return 1.0 if Input.is_key_pressed(k) else 0.0
