@tool
class_name HD2DTexelAudit
extends RefCounted
## Audit de la densité de texels (pixels de texture par unité du monde) de tout ce qui est visible, pour garder des pixels de taille apparente
## homogène : la référence du projet est PIXELS_PER_UNIT = 32. Un écart relatif > 12 % est signalé.

const TARGET := 32.0


static func report(root: Node) -> Dictionary:
	var rows: Array = []
	for n in root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := n as MultiMeshInstance3D
		var mat := mmi.material_override as ShaderMaterial
		if mat == null or mmi.multimesh == null:
			continue
		var tex: Texture2D = mat.get_shader_parameter("albedo_tex")
		if tex == null:
			continue
		var smin := 1e9
		var smax := 0.0
		for i in mmi.multimesh.instance_count:
			var sc := mmi.multimesh.get_instance_transform(i).basis.x.length()
			smin = minf(smin, sc)
			smax = maxf(smax, sc)
		var is_sprite := mmi.multimesh.mesh is QuadMesh
		var d_lo := 0.0
		var d_hi := 0.0
		var kind := ""
		if is_sprite:                                  # sprite : 1 px de texture = 1/32 unité x échelle de l'instance
			d_lo = TARGET / smax
			d_hi = TARGET / smin
			kind = "sprite"
		else:                                          # géométrie texturée : le shader compense l'échelle (UV x échelle), densité = texture / world_size
			var uvs := float(mat.get_shader_parameter("uv_scale"))
			d_lo = tex.get_width() * uvs
			d_hi = d_lo
			kind = "mesh"
		rows.append({"name": mmi.name, "kind": kind, "count": mmi.multimesh.instance_count, "scale_min": snappedf(smin, 0.01), "scale_max": snappedf(smax, 0.01),
				"texels_per_unit_min": snappedf(d_lo, 0.1), "texels_per_unit_max": snappedf(d_hi, 0.1)})
	var terr := root.get_node_or_null("Terrain")
	var others: Array = []
	if terr:
		others.append({"name": "Terrain (textures de sol)", "kind": "ground", "texels_per_unit_min": TARGET, "texels_per_unit_max": TARGET, "note": "textures 32 px = 1 unité, 64 px = 2 unités"})
	for n in root.find_children("*", "Sprite3D", true, false):
		var sp := n as Sprite3D
		others.append({"name": str(sp.get_parent().name) + "/" + sp.name, "kind": "character", "texels_per_unit_min": snappedf(1.0 / sp.pixel_size, 0.1),
				"texels_per_unit_max": snappedf(1.0 / sp.pixel_size, 0.1)})
	return {"target": TARGET, "assets": rows, "others": others}


static func format(rep: Dictionary) -> String:
	var groups: Dictionary = {}
	for r in (rep["assets"] as Array) + (rep["others"] as Array):
		var nm: String = r["name"]
		var fam := nm.get_slice("_", 1) if nm.begins_with("Veg_") else nm.get_slice("_", 0)
		var key: String = "%s:%s" % [r["kind"], fam]
		if not groups.has(key):
			groups[key] = {"lo": 1e9, "hi": 0.0, "n": 0}
		groups[key]["lo"] = minf(groups[key]["lo"], float(r["texels_per_unit_min"]))
		groups[key]["hi"] = maxf(groups[key]["hi"], float(r["texels_per_unit_max"]))
		groups[key]["n"] += int(r.get("count", 1))
	var out := "AUDIT TEXELS (cible %.0f px/unité)\n" % float(rep["target"])
	var worst := 0.0
	var keys := groups.keys()
	keys.sort()
	for k in keys:
		var g: Dictionary = groups[k]
		var dev := maxf(absf(float(g["lo"]) / TARGET - 1.0), absf(float(g["hi"]) / TARGET - 1.0))
		worst = maxf(worst, dev)
		out += "  %-24s %7d inst  %6.1f .. %6.1f px/u  %s\n" % [k, int(g["n"]), float(g["lo"]), float(g["hi"]), "" if dev <= 0.12 else "  <-- écart %.0f %%" % (dev * 100.0)]
	out += "écart maximal : %.0f %%" % (worst * 100.0)
	return out
