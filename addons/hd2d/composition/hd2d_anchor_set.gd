@tool
class_name HD2DAnchorSet
extends RefCounted
## Ensemble indexé d'ancres, avec requêtes par type / étiquettes / hôte.

var anchors: Array[HD2DAnchor] = []
var _by_kind: Dictionary = {}


func add(a: HD2DAnchor) -> HD2DAnchor:
	anchors.append(a)
	if not _by_kind.has(a.kind):
		_by_kind[a.kind] = []
	(_by_kind[a.kind] as Array).append(a)
	return a


func of_kind(kind: StringName) -> Array:
	return _by_kind.get(kind, [])


func count(kind: StringName = &"") -> int:
	return anchors.size() if kind == &"" else of_kind(kind).size()


func query(kinds: Array, need_tags: Array = [], forbid_tags: Array = []) -> Array[HD2DAnchor]:
	var out: Array[HD2DAnchor] = []
	for k in kinds:
		for a in of_kind(StringName(k)):
			var ok := true
			for t in need_tags:
				if not (a as HD2DAnchor).has_tag(StringName(t)):
					ok = false
					break
			if ok:
				for t in forbid_tags:
					if (a as HD2DAnchor).has_tag(StringName(t)):
						ok = false
						break
			if ok:
				out.append(a)
	return out
