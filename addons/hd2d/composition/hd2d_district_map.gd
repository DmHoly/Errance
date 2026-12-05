@tool
class_name HD2DDistrictMap
extends RefCounted
## Quartiers procéduraux : partition de Voronoï (graines semées par le biome) dont les frontières sont déformées par un bruit, pour éviter
## des limites rectilignes. Chaque quartier porte un type et des paramètres libres (dictionnaire) : le moteur n'en connaît pas le sens.

var seeds: Array[Dictionary] = []        ## {"pos": Vector2, "type": StringName, "params": Dictionary}
var warp := 6.0                          ## amplitude de déformation des frontières (unités)
var _noise := FastNoiseLite.new()


func _init(seed_value := 1) -> void:
	_noise.seed = seed_value * 17 + 3
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.05


func add(pos: Vector2, type: StringName, params := {}) -> int:
	seeds.append({"pos": pos, "type": type, "params": params})
	return seeds.size() - 1


func _warped(x: float, z: float) -> Vector2:
	return Vector2(x + _noise.get_noise_2d(x, z) * warp, z + _noise.get_noise_2d(x + 91.0, z - 37.0) * warp)


## Indice du quartier au point (x, z).
func index_at(x: float, z: float) -> int:
	var p := _warped(x, z)
	var best := 0
	var bd := INF
	for i in seeds.size():
		var d := p.distance_squared_to(seeds[i]["pos"])
		if d < bd:
			bd = d
			best = i
	return best


func at(x: float, z: float) -> Dictionary:
	return seeds[index_at(x, z)]


## Distance (approchée) à la frontière la plus proche : sert à fondre les transitions entre quartiers.
func border_distance(x: float, z: float) -> float:
	var p := _warped(x, z)
	var d1 := INF
	var d2 := INF
	for s in seeds:
		var d := p.distance_to(s["pos"])
		if d < d1:
			d2 = d1
			d1 = d
		elif d < d2:
			d2 = d
	return (d2 - d1) * 0.5
