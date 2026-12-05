@tool
class_name HD2DProfile
extends Resource
## Base des profils HD-2D : (dé)sérialisation JSON des variables exportées, pour l'échange avec les outils Python.

const _SKIP := ["resource_local_to_scene", "resource_path", "resource_name", "resource_scene_unique_id"]


func to_dict() -> Dictionary:
	var d := {}
	for p in get_property_list():
		if not (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (p["usage"] & PROPERTY_USAGE_STORAGE):
			continue
		var v: Variant = get(p["name"])
		d[p["name"]] = _encode(v)
	return d


func from_dict(d: Dictionary) -> void:
	for k in d:
		if k in self:
			var cur: Variant = get(k)
			set(k, _decode(d[k], typeof(cur)))


func save_json(path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t"))
	return OK


static func load_json_into(profile: HD2DProfile, path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	profile.from_dict(parsed)
	return true


static func _encode(v: Variant) -> Variant:
	match typeof(v):
		TYPE_COLOR:
			return (v as Color).to_html(false)
		TYPE_VECTOR2, TYPE_VECTOR2I:
			return [v.x, v.y]
		TYPE_VECTOR3:
			return [v.x, v.y, v.z]
	return v


static func _decode(v: Variant, type: int) -> Variant:
	match type:
		TYPE_COLOR:
			return Color.html(v)
		TYPE_VECTOR2:
			return Vector2(v[0], v[1])
		TYPE_VECTOR3:
			return Vector3(v[0], v[1], v[2])
		TYPE_INT:
			return int(v)
	return v
