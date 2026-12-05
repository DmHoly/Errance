@tool
class_name HD2DAnchor
extends RefCounted
## Point d'ancrage sémantique : un endroit d'un objet hôte où quelque chose peut légitimement être posé (façade, toit, bord de trottoir…).
## Le générateur d'hôte les émet ; HD2DPlacer y pose les objets selon des règles. Le moteur ne connaît aucun type concret : `kind` est une étiquette libre.

var kind: StringName
var pos := Vector3.ZERO
var normal := Vector3.UP                 ## direction vers l'extérieur de l'hôte (face) ou haut (toit)
var tangent := Vector3.RIGHT             ## direction le long de laquelle l'espace libre s'étend
var host := -1                           ## identifiant de l'objet hôte (bâtiment, rue…)
var level := 0                           ## étage (pour les ancres de façade)
var tags := PackedStringArray()          ## qualificatifs : "street", "alley", "camera_side", "plaza"…
var free_length := 1.0                   ## longueur libre restante le long de `tangent`
var free_depth := 1.0                    ## profondeur libre perpendiculaire (hors hôte)
var free_height := 1.0
var used: Array[StringName] = []         ## identifiants d'objets déjà posés ici


func has_tag(t: StringName) -> bool:
	return tags.has(String(t))


func _init(k: StringName = &"", p := Vector3.ZERO, n := Vector3.UP, h := -1) -> void:
	kind = k
	pos = p
	normal = n
	host = h
	tangent = Vector3.UP.cross(n).normalized() if absf(n.y) < 0.9 else Vector3.RIGHT
