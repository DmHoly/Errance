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
var fov_deg := 26.0                          ## champ vertical de la caméra (pour estimer la largeur visible à une profondeur donnée)
var aspect := 16.0 / 9.0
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
	fov_deg = profile.fov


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


# ---------------------------------------------------------------- plans de profondeur, cadrage, point focal

## Coordonnées « écran » d'un volume vu d'un personnage placé en `hero` : t = profondeur relative (>0 : entre le personnage et la caméra, <0 :
## derrière lui), u = écart latéral à l'axe de visée, visible = demi-largeur visible à cette profondeur.
func screen_coords(center: Vector2, hero: Vector2) -> Dictionary:
	var dir := toward_camera()
	var rel := center - hero
	var dh := horizontal_distance()
	var t := rel.dot(dir) / dh
	var u := rel.x * dir.y - rel.y * dir.x
	var dist_cam := distance * (1.0 - t)
	var visible := tan(deg_to_rad(fov_deg * 0.5)) * aspect * maxf(dist_cam, 1.0)
	return {"t": t, "u": u, "visible": visible, "in_frame": absf(u) < visible * 0.97 and t < 0.92}


## Plan de profondeur : "foreground" (près de la caméra), "main" (autour du personnage), "background".
func depth_plane(center: Vector2, hero: Vector2) -> StringName:
	var t: float = screen_coords(center, hero)["t"]
	if t > 0.32:
		return &"foreground"
	if t < -0.28:
		return &"background"
	return &"main"


## Distribue des RÔLES à des emprises (Array de Rect2) selon plusieurs positions de référence du personnage :
##   "frame"  : volume de premier plan sur les bords de l'écran (cadrage) ; au plus 2 par position (un à gauche, un à droite)
##   "focal"  : volume d'arrière-plan proche du centre de l'écran (point focal) ; un par position
## Les autres emprises reçoivent leur plan de profondeur. Un rect porte le rôle de plus haute priorité obtenu sur l'ensemble des positions.
func assign_roles(rects: Array, hero_refs: Array) -> Array:
	var roles: Array = []
	roles.resize(rects.size())
	for i in rects.size():
		roles[i] = String(depth_plane((rects[i] as Rect2).get_center(), hero_refs[0] if not hero_refs.is_empty() else Vector2.ZERO))
	for h in hero_refs:
		var best_left := -1
		var best_right := -1
		var score_left := -INF
		var score_right := -INF
		var best_focal := -1
		var focal_score := INF
		for i in rects.size():
			var c: Vector2 = (rects[i] as Rect2).get_center()
			var sc := screen_coords(c, h)
			if not sc["in_frame"]:
				continue
			var t: float = sc["t"]
			var u: float = sc["u"]
			var vis: float = sc["visible"]
			if t > 0.1 and t < 0.6 and absf(u) > vis * 0.45:                   # bord d'écran, plan proche : candidat de cadrage
				var s := absf(u) - 3.0 * absf(t - 0.3) * vis * 0.2
				if u < 0.0 and s > score_left:
					score_left = s
					best_left = i
				elif u > 0.0 and s > score_right:
					score_right = s
					best_right = i
			if t < -0.25 and t > -1.0 and absf(u) < vis * 0.3:                 # fond, proche du centre : candidat focal
				var f := absf(u) + absf(t + 0.55) * 8.0
				if f < focal_score:
					focal_score = f
					best_focal = i
		if best_left >= 0:
			roles[best_left] = "frame"
		if best_right >= 0 and roles[best_right] != "frame":
			roles[best_right] = "frame"
		if best_focal >= 0 and roles[best_focal] != "frame":
			roles[best_focal] = "focal"
	return roles
