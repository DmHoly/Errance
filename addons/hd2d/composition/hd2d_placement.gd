@tool
class_name HD2DPlacementRule
extends RefCounted
## Règle de placement contextuel : « un objet de type `id` peut se poser sur une ancre de l'un des types `anchor_kinds`, si… ».
## Tout est donnée : le moteur ne sait pas ce qu'est un climatiseur ou une enseigne, seulement qu'il exige une ancre de façade, occupe 0,9 de long,
## ne cohabite pas avec un balcon, et apparaît selon un champ de densité.

var id: StringName
var anchor_kinds: Array = []
var need_tags: Array = []                ## étiquettes requises sur l'ancre
var forbid_tags: Array = []
var length := 1.0                        ## longueur occupée le long de l'ancre
var depth := 0.5                         ## saillie / profondeur occupée
var height := 0.5
var min_level := 0                       ## étage minimal (façade)
var max_level := 999
var min_spacing := 0.0                   ## distance minimale entre deux objets du même id
var max_per_host := 999
var conflicts: Array = []                ## ids d'objets incompatibles sur la même ancre
var requires: Array = []                 ## ids qui doivent déjà être sur le MÊME hôte (ex. un auvent exige une devanture)
var density: Callable                    ## (ctx: Dictionary) -> float [0, 1] ; absent = 1
var fill := false                        ## vrai : occupe tout l'espace libre de l'ancre (devanture, auvent)
var priority := 0                        ## ordre d'application (petit = d'abord)
var tag := &""                           ## libre : le biome y range le nom de son constructeur

static func make(p_id: StringName, kinds: Array, props := {}) -> HD2DPlacementRule:
	var r := HD2DPlacementRule.new()
	r.id = p_id
	r.anchor_kinds = kinds
	for k in props:
		r.set(k, props[k])
	return r
