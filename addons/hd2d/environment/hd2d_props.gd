class_name HD2DProps
extends RefCounted
## Instanciation de modèles GLB de l'Asset Factory avec leurs matériaux pixel art, et collisions simples.

## materials : { nom_du_nœud_dans_le_glb : Material }. Renvoie un Node3D posé à l'origine (base du modèle à y = 0).
static func spawn(glb_path: String, materials: Dictionary) -> Node3D:
	var scene := load(glb_path) as PackedScene
	if scene == null:
		push_error("HD2DProps: modèle introuvable %s (lancer l'import Godot : godot --headless --import)" % glb_path)
		return Node3D.new()
	var root := scene.instantiate() as Node3D
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.mesh = with_tangents(m.mesh)
		var mat: Material = materials.get(m.name)
		if mat == null and m.get_parent() != null:
			mat = materials.get(m.get_parent().name)
		if mat != null:
			for s in m.mesh.get_surface_count():
				m.set_surface_override_material(s, mat)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return root


static func add_box_collision(node: Node3D, size: Vector3, center: Vector3) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	cs.position = center
	body.add_child(cs)
	node.add_child(body)


static func add_cylinder_collision(node: Node3D, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	cs.position = Vector3(0, height * 0.5, 0)
	body.add_child(cs)
	node.add_child(body)


## Les GLB exportés n'embarquent pas de tangentes : nécessaires aux normal maps.
static func with_tangents(src: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in src.get_surface_count():
		var st := SurfaceTool.new()
		st.create_from(src, s)
		if not (src.surface_get_format(s) & Mesh.ARRAY_FORMAT_NORMAL):
			st.generate_normals()
		st.generate_tangents()
		st.commit(out)
	return out
