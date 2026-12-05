@tool
class_name HD2DMeshBatch
extends RefCounted
## Assemble des primitives (boîtes, cylindres) en UN seul maillage : un bâtiment = un draw call, quel que soit le nombre de volumes et de modules.
## Chaque sommet porte COLOR (teinte / couleur d'émission) et CUSTOM0 (4 flottants libres : le biome y met graine, hauteur, variante, largeur de travée).

var _st := SurfaceTool.new()
var count := 0


func _init() -> void:
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)


func _v(p: Vector3, n: Vector3, col: Color, custom: Color) -> void:
	_st.set_normal(n)
	_st.set_color(col)
	_st.set_custom(0, custom)
	_st.add_vertex(p)


func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, col: Color, custom: Color) -> void:
	_v(a, n, col, custom)
	_v(b, n, col, custom)
	_v(c, n, col, custom)
	_v(a, n, col, custom)
	_v(c, n, col, custom)
	_v(d, n, col, custom)


## Boîte orientée : centre, dimensions locales, orientation. Les 6 faces ont des normales plates.
func add_box(center: Vector3, size: Vector3, col: Color, custom: Color, basis := Basis.IDENTITY) -> void:
	var h := size * 0.5
	var xs := basis.x * h.x
	var ys := basis.y * h.y
	var zs := basis.z * h.z
	var c := center
	_quad(c - xs - ys + zs, c + xs - ys + zs, c + xs + ys + zs, c - xs + ys + zs, basis.z, col, custom)      # +z
	_quad(c + xs - ys - zs, c - xs - ys - zs, c - xs + ys - zs, c + xs + ys - zs, -basis.z, col, custom)     # -z
	_quad(c + xs - ys + zs, c + xs - ys - zs, c + xs + ys - zs, c + xs + ys + zs, basis.x, col, custom)      # +x
	_quad(c - xs - ys - zs, c - xs - ys + zs, c - xs + ys + zs, c - xs + ys - zs, -basis.x, col, custom)     # -x
	_quad(c - xs + ys + zs, c + xs + ys + zs, c + xs + ys - zs, c - xs + ys - zs, basis.y, col, custom)      # +y
	_quad(c - xs - ys - zs, c + xs - ys - zs, c + xs - ys + zs, c - xs - ys + zs, -basis.y, col, custom)     # -y
	count += 1


## Cylindre vertical (axe Y) à `segments` facettes, rayon haut/bas distincts (cône tronqué si différents).
func add_cylinder(center: Vector3, r_bottom: float, r_top: float, height: float, col: Color, custom: Color, segments := 10) -> void:
	var y0 := center.y - height * 0.5
	var y1 := center.y + height * 0.5
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var nm := ((d0 + d1) * 0.5).normalized()
		var p00 := Vector3(center.x, y0, center.z) + d0 * r_bottom
		var p01 := Vector3(center.x, y0, center.z) + d1 * r_bottom
		var p10 := Vector3(center.x, y1, center.z) + d0 * r_top
		var p11 := Vector3(center.x, y1, center.z) + d1 * r_top
		_quad(p01, p00, p10, p11, nm, col, custom)
		_v(Vector3(center.x, y1, center.z), Vector3.UP, col, custom)
		_v(p11, Vector3.UP, col, custom)
		_v(p10, Vector3.UP, col, custom)
	count += 1


func commit() -> ArrayMesh:
	return _st.commit()
