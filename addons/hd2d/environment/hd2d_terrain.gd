class_name HD2DTerrain
extends Node3D
## Terrain modulaire à cellules : une hauteur et un type de matériau par cellule d'1 x 1 unité. Génère un mesh (une surface par matériau),
## des falaises là où les hauteurs diffèrent, et une collision où les marches de 0,5 unité deviennent des rampes franchissables.

const STEP_MAX := 0.5001                       ## dénivelé franchi en marchant (sinon : falaise)
const SKIRT := 2.0

var width := 0
var depth := 0
var heights := PackedFloat32Array()
var kinds := PackedStringArray()
var material_for: Callable                      ## (clé "top:<kind>" | "side:<kind>") -> Material
var tint_noise := FastNoiseLite.new()
var tint_amount := 0.14

var _tools: Dictionary = {}
var _col_faces := PackedVector3Array()


func setup(w: int, d: int, h: PackedFloat32Array, k: PackedStringArray) -> void:
	width = w
	depth = d
	heights = h
	kinds = k
	tint_noise.frequency = 0.07
	tint_noise.seed = 7


func height_cell(x: int, z: int) -> float:
	if x < 0 or z < 0 or x >= width or z >= depth:
		return -SKIRT
	return heights[z * width + x]


func kind_cell(x: int, z: int) -> String:
	return kinds[clampi(z, 0, depth - 1) * width + clampi(x, 0, width - 1)]


func height_at(x: float, z: float) -> float:
	return height_cell(floori(x), floori(z))


func build() -> void:
	for c in get_children():
		c.queue_free()
	_tools.clear()
	_col_faces.clear()
	for z in depth:
		for x in width:
			_cell(x, z)
	var mesh := ArrayMesh.new()
	for key in _tools:
		var st := _tools[key] as SurfaceTool
		st.generate_tangents()
		st.commit(mesh)
	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = mesh
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_col_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


func _st(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if material_for.is_valid():
			st.set_material(material_for.call(key))
		_tools[key] = st
	return _tools[key]


func _tint(x: float, z: float) -> Color:
	var n := tint_noise.get_noise_2d(x, z)
	var v := 1.0 + n * tint_amount * 2.0
	return Color(v, v * (1.0 + n * 0.02), v * (1.0 - n * 0.05))


func _cell(x: int, z: int) -> void:
	var h := heights[z * width + x]
	var kind := kinds[z * width + x]
	var st := _st("top:" + kind)
	var a := Vector3(x, h, z)
	var b := Vector3(x + 1, h, z)
	var c := Vector3(x + 1, h, z + 1)
	var d := Vector3(x, h, z + 1)
	_tri(st, [a, d, c], [Vector2(a.x, a.z), Vector2(d.x, d.z), Vector2(c.x, c.z)], Vector3.UP, true)
	_tri(st, [a, c, b], [Vector2(a.x, a.z), Vector2(c.x, c.z), Vector2(b.x, b.z)], Vector3.UP, true)
	_col_tri([a, d, c], Vector3.UP)
	_col_tri([a, c, b], Vector3.UP)
	for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nh := height_cell(x + dir.x, z + dir.y)
		if nh >= h - 0.001:
			continue
		var out := Vector3(dir.x, 0, dir.y)
		var p0: Vector3
		var p1: Vector3
		if dir == Vector2i(1, 0):
			p0 = Vector3(x + 1, 0, z); p1 = Vector3(x + 1, 0, z + 1)
		elif dir == Vector2i(-1, 0):
			p0 = Vector3(x, 0, z + 1); p1 = Vector3(x, 0, z)
		elif dir == Vector2i(0, 1):
			p0 = Vector3(x + 1, 0, z + 1); p1 = Vector3(x, 0, z + 1)
		else:
			p0 = Vector3(x, 0, z); p1 = Vector3(x + 1, 0, z)
		var diff := h - nh
		var side_kind := "cliff"
		if kind.begins_with("cobble"):
			side_kind = "cobble"
		elif diff <= 1.01 and (kind.begins_with("grass") or kind == "dirt" or kind == "sand"):
			side_kind = "dirt" if kind != "sand" else "sand"
		var sst := _st("side:" + side_kind)
		var u0 := p0.x + p0.z
		var u1 := p1.x + p1.z
		var q := [Vector3(p0.x, nh, p0.z), Vector3(p1.x, nh, p1.z), Vector3(p1.x, h, p1.z), Vector3(p0.x, h, p0.z)]
		var uvs := [Vector2(u0, nh), Vector2(u1, nh), Vector2(u1, h), Vector2(u0, h)]
		_tri(sst, [q[0], q[1], q[2]], [uvs[0], uvs[1], uvs[2]], out, false)
		_tri(sst, [q[0], q[2], q[3]], [uvs[0], uvs[2], uvs[3]], out, false)
		if diff <= STEP_MAX and nh > -SKIRT + 0.1:
			# rampe de collision à 45 degrés dans la cellule inférieure, pour que le CharacterBody3D monte les marches
			var back := -out * 0.5                     # f0/f1 : arête basse décalée de 0,5 vers l'extérieur de la falaise
			var r0 := Vector3(p0.x, h, p0.z)
			var r1 := Vector3(p1.x, h, p1.z)
			var f0 := Vector3(p0.x, nh, p0.z) - back
			var f1 := Vector3(p1.x, nh, p1.z) - back
			_col_tri([r0, f0, f1], Vector3.UP)
			_col_tri([r0, f1, r1], Vector3.UP)
		else:
			_col_tri([q[0], q[1], q[2]], out)
			_col_tri([q[0], q[2], q[3]], out)


func _tri(st: SurfaceTool, p: Array, uv: Array, outward: Vector3, tinted: bool) -> void:
	var order := _front_order(p, outward)
	for i in order:
		st.set_normal(outward)
		st.set_uv(uv[i])
		st.set_color(_tint(p[i].x, p[i].z) if tinted else _tint(p[i].x + p[i].y * 3.0, p[i].z))
		st.add_vertex(p[i])


func _col_tri(p: Array, outward: Vector3) -> void:
	for i in _front_order(p, outward):
		_col_faces.append(p[i])


## Godot considère les faces avant comme étant dans le sens horaire : on inverse l'ordre si la normale géométrique va vers l'extérieur.
func _front_order(p: Array, outward: Vector3) -> Array:
	var n: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
	return [0, 2, 1] if n.dot(outward) > 0.0 else [0, 1, 2]
