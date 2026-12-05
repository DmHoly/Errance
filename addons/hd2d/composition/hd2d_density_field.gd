@tool
class_name HD2DDensityField
extends RefCounted
## Champ de densité 2D : somme de taches gaussiennes (centres d'intérêt) modulée par un bruit corrélé. Sert à répartir détails, lumières, déchets…
## selon des centres (devantures, bouches d'aération, ruelles) plutôt qu'au hasard uniforme.

var blobs: Array[Vector4] = []           ## (x, z, rayon, force)
var base := 0.0
var noise_amount := 0.25
var _noise := FastNoiseLite.new()


func _init(seed_value := 1, frequency := 0.09) -> void:
	_noise.seed = seed_value * 13 + 5
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = frequency


func add_blob(x: float, z: float, radius: float, strength := 1.0) -> void:
	blobs.append(Vector4(x, z, radius, strength))


func value(x: float, z: float) -> float:
	var v := base
	for b in blobs:
		var d2 := (x - b.x) * (x - b.x) + (z - b.y) * (z - b.y)
		v += b.w * exp(-d2 / (2.0 * b.z * b.z))
	v *= 1.0 + noise_amount * _noise.get_noise_2d(x, z)
	return clampf(v, 0.0, 1.0)
