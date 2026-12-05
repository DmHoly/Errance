class_name HD2DTerrain
extends Node3D
## Terrain en champ de hauteurs continu (résolution configurable, 2 points par unité par défaut) : pentes douces, talus, falaises.
## Le dessus est habillé par terrain_splat.gdshader, qui bascule en roche sur les pentes raides. La collision est le mesh lui-même
## (le CharacterBody3D monte jusqu'à floor_max_angle, au-delà c'est un mur).

var width := 0                    ## unités du monde
var depth := 0
var res := 2                      ## points par unité
var heights := PackedFloat32Array()
var material: Material
var tint_noise := FastNoiseLite.new()
var tint_amount := 0.12

var _nx := 0
var _nz := 0


func setup(w: int, d: int, resolution: int, h: PackedFloat32Array) -> void:
	width = w
	depth = d
	res = resolution
	_nx = w * res + 1
	_nz = d * res + 1
	assert(h.size() == _nx * _nz, "HD2DTerrain: taille de tableau de hauteurs incorrecte")
	heights = h
	tint_noise.frequency = 0.06
	tint_noise.seed = 7


func vertex_count() -> Vector2i:
	return Vector2i(_nx, _nz)


func _h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, _nz - 1) * _nx + clampi(ix, 0, _nx - 1)]


func height_at(x: float, z: float) -> float:
	var fx := clampf(x * res, 0.0, _nx - 1.001)
	var fz := clampf(z * res, 0.0, _nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	return lerpf(lerpf(_h(ix, iz), _h(ix + 1, iz), tx), lerpf(_h(ix, iz + 1), _h(ix + 1, iz + 1), tx), tz)


func slope_at(x: float, z: float) -> float:
	var e := 0.5 / res
	var dx := (height_at(x + e, z) - height_at(x - e, z)) / (2.0 * e)
	var dz := (height_at(x, z + e) - height_at(x, z - e)) / (2.0 * e)
	return sqrt(dx * dx + dz * dz)


func build() -> void:
	for c in get_children():
		c.queue_free()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if material:
		st.set_material(material)
	var step := 1.0 / res
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	pos.resize(_nx * _nz)
	nrm.resize(_nx * _nz)
	for iz in _nz:
		for ix in _nx:
			var i := iz * _nx + ix
			pos[i] = Vector3(ix * step, _h(ix, iz), iz * step)
			var dx := (_h(ix + 1, iz) - _h(ix - 1, iz)) / (2.0 * step)
			var dz := (_h(ix, iz + 1) - _h(ix, iz - 1)) / (2.0 * step)
			nrm[i] = Vector3(-dx, 1.0, -dz).normalized()
	var col_faces := PackedVector3Array()
	for iz in _nz - 1:
		for ix in _nx - 1:
			var i00 := iz * _nx + ix
			var i10 := i00 + 1
			var i01 := i00 + _nx
			var i11 := i01 + 1
			var flip := ((ix + iz) & 1) == 1                      # alterne la diagonale pour éviter les artefacts directionnels
			var tris := [[i00, i01, i11], [i00, i11, i10]] if not flip else [[i00, i01, i10], [i10, i01, i11]]
			for t in tris:
				var a: Vector3 = pos[t[0]]
				var b: Vector3 = pos[t[1]]
				var c: Vector3 = pos[t[2]]
				var order := [0, 1, 2]
				if (b - a).cross(c - a).y > 0.0:                  # faces avant = sens horaire vu du dessus
					order = [0, 2, 1]
				for k in order:
					var idx: int = t[k]
					st.set_normal(nrm[idx])
					st.set_uv(Vector2(pos[idx].x, pos[idx].z))
					var n := tint_noise.get_noise_2d(pos[idx].x, pos[idx].z)
					var v := 1.0 + n * tint_amount * 2.0
					st.set_color(Color(v, v * (1.0 + n * 0.03), v * (1.0 - n * 0.05)))
					st.add_vertex(pos[idx])
					col_faces.append(pos[idx])
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "TerrainMesh"
	mi.mesh = st.commit()
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(col_faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
