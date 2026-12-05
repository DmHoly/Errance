@tool
class_name HD2DArtDirector
extends RefCounted
## Directeur artistique procédural : indépendant du biome, il raisonne sur la PROJECTION de la caméra, pas sur le monde en soi.
## Il fournit au générateur de scène :
##   - le volume de visibilité (tube caméra -> personnage) de chaque zone navigable, donc la hauteur maximale qu'un volume bâti ou végétal
##     peut avoir à un endroit donné sans masquer le personnage (clearance) ;
##   - un champ de masses cohérent (bruit basse fréquence) pour grouper les volumes au lieu de les distribuer uniformément ;
##   - un rythme le long du parcours (zones étroites / denses / ouvertes) ;
##   - des mesures analytiques (taux d'occlusion du parcours) pour la validation automatique.
## Convention : la caméra HD2DCamera regarde vers -Z (yaw 0), tournée de yaw_deg ; elle se place à distance/zoom du point de visée.

var pitch_deg := 38.0
var yaw_deg := 0.0
var distance := 28.0                        ## distance effective caméra -> point de visée (distance / zoom)
var hero_height := 0.9                      ## hauteur de la tête du personnage (unités)
var tube_margin := 1.7                      ## demi-largeur du tube de visibilité autour du rayon caméra -> tête
var tube_growth := 0.05                     ## élargissement du tube par unité de distance horizontale (perspective)
var vertical_margin := 0.6                  ## marge sous le rayon : un volume doit rester sous cette hauteur
var seed := 1
var enabled := true                          ## faux : aucune contrainte de visibilité ni de rythme (comparaison « sans directeur »)

var nav := PackedVector2Array()             ## points navigables échantillonnés (x, z)
var zones: Array = []                       ## rythme le long de z : {"z0", "z1", "kind", "height", "gap"}

var last_blocker: Array = []
var _noise := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()


func _init(s := 1) -> void:
	seed = s
	_rng.seed = s
	_noise.seed = s * 31 + 7
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.045


func configure_camera(profile: HD2DCameraProfile, zoom := 1.0) -> void:
	pitch_deg = profile.pitch_deg
	yaw_deg = profile.yaw_deg
	distance = profile.distance / maxf(zoom, 0.01)


## Direction horizontale (unitaire) du personnage vers la caméra.
func toward_camera() -> Vector2:
	return Vector2(sin(deg_to_rad(yaw_deg)), cos(deg_to_rad(yaw_deg)))


func horizontal_distance() -> float:
	return distance * cos(deg_to_rad(pitch_deg))


func camera_height() -> float:
	return hero_height + distance * sin(deg_to_rad(pitch_deg))


func set_navigable(points: PackedVector2Array) -> void:
	nav = points


## Hauteur maximale d'un volume dont l'emprise est le rectangle (centre, demi-dimensions) : le plus bas des rayons caméra -> tête
## qui traversent l'emprise, moins une marge. INF si l'emprise ne coupe aucun tube.
func clearance(center: Vector2, half: Vector2) -> float:
	if not enabled:
		return INF
	var dir := toward_camera()
	var dh := horizontal_distance()
	var ch := camera_height()
	var best := INF
	var samples: Array[Vector2] = []
	for sx in [-1.0, 0.0, 1.0]:
		for sz in [-1.0, 0.0, 1.0]:
			samples.append(center + Vector2(half.x * sx, half.y * sz))
	for q in nav:
		for s in samples:
			var rel := s - q
			var t := rel.dot(dir) / dh
			if t <= 0.03 or t >= 0.98:
				continue
			var lateral := absf(rel.x * dir.y - rel.y * dir.x)
			if lateral < tube_margin + tube_growth * t * dh:
				var hh := hero_height + t * (ch - hero_height) - vertical_margin
				if hh < best:
					best = hh
					last_blocker = [q, s, t, lateral]
	return best


## Champ de masses [0, 1] : variation lente et cohérente (des quartiers entiers haut/bas), pas du bruit par volume.
func mass(x: float, z: float) -> float:
	if not enabled:
		return _rng.randf()                          # hauteurs indépendantes d'un volume à l'autre : distribution uniforme
	return clampf(_noise.get_noise_2d(x, z) * 0.9 + 0.5, 0.0, 1.0)


func zone_at(z: float) -> Dictionary:
	if not enabled:
		return {"kind": "dense", "height": 1.0, "gap": 0.1}
	for zn in zones:
		if z >= float(zn["z0"]) and z < float(zn["z1"]):
			return zn
	return {"kind": "dense", "height": 1.0, "gap": 0.1}


## Taux d'occlusion analytique : part des points navigables dont le segment tête -> caméra traverse l'un des volumes (AABB monde).
func occlusion_rate(boxes: Array, terrain_y := 0.0) -> float:
	if nav.is_empty():
		return 0.0
	var dir := toward_camera()
	var dh := horizontal_distance()
	var blocked := 0
	for q in nav:
		var a := Vector3(q.x, terrain_y + hero_height, q.y)
		var b := Vector3(q.x + dir.x * dh, terrain_y + camera_height(), q.y + dir.y * dh)
		for box in boxes:
			if (box as AABB).intersects_segment(a, b) != null:
				blocked += 1
				break
	return float(blocked) / nav.size()
