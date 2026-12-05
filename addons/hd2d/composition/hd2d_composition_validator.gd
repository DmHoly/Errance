@tool
class_name HD2DCompositionValidator
extends RefCounted
## Mesures automatiques d'une composition. Deux familles :
##   - mesures d'IMAGE (sur la capture réelle du moteur) : densité visuelle, contraste local, cohérence de palette, exposition ;
##   - mesures de SCÈNE (analytiques) : répartition des masses (indice de Clark-Evans), espace négatif, taux d'occlusion du parcours.
## Les seuils (THRESHOLDS) définissent « réussi » ; ils sont volontairement lisibles et modifiables, pas calibrés pour passer.

const THRESHOLDS := {
	"hero_visibility": {"min": 0.90},          # part des pixels du personnage visibles (rendu avec/sans test de profondeur)
	"path_visible": {"min": 0.80},             # part des points du chemin (devant le personnage) vus de la caméra
	"path_contrast": {"min": 0.035},           # écart de luminance chemin / bas-côtés
	"occlusion_rate": {"max": 0.05},           # part des positions navigables dont le segment tête -> caméra traverse un volume
	"density": {"min": 0.03, "max": 0.16},     # densité de contours (gradient moyen normalisé) : ni vide ni bruit
	"busy_blocks": {"max": 0.45},              # part des blocs 16 px très chargés
	"local_contrast": {"min": 0.045},          # écart-type de luminance moyen par bloc de 32 px
	"mass_coherence": {"min": 0.15},           # indice de Moran des hauteurs entre lots voisins : > 0 = quartiers hauts/bas cohérents (masses)
	"open_ratio": {"min": 0.12, "max": 0.55},  # espace négatif (part du couloir visible sans volume bâti)
	"palette_coherence": {"min": 0.60},        # part des pixels colorés dans les 3 teintes dominantes (sur 12)
	"overexposed": {"max": 0.04},              # part des pixels > 0,97 de luminance
	"flicker": {"max": 0.5},                   # écart moyen entre images consécutives, scène immobile, sans pluie (0-255)
	"gpu_ms": {"max": 8.0},
}


static func luminance_grid(img: Image, w := 480) -> Dictionary:
	var im := img.duplicate() as Image
	var h := int(round(float(im.get_height()) * w / im.get_width()))
	im.resize(w, h, Image.INTERPOLATE_BILINEAR)
	im.convert(Image.FORMAT_RGB8)
	var data := im.get_data()
	var lum := PackedFloat32Array()
	lum.resize(w * h)
	for i in w * h:
		lum[i] = (data[i * 3] * 0.2126 + data[i * 3 + 1] * 0.7152 + data[i * 3 + 2] * 0.0722) / 255.0
	return {"w": w, "h": h, "lum": lum, "rgb": data}


static func image_metrics(img: Image) -> Dictionary:
	var g := luminance_grid(img)
	var w: int = g["w"]
	var h: int = g["h"]
	var lum: PackedFloat32Array = g["lum"]
	var rgb: PackedByteArray = g["rgb"]
	# densité de contours : gradient moyen (différences finies) ; blocs chargés : écart-type local élevé
	var grad := 0.0
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var i := y * w + x
			grad += absf(lum[i + 1] - lum[i - 1]) + absf(lum[i + w] - lum[i - w])
	grad /= float((w - 2) * (h - 2)) * 2.0
	var busy := 0
	var blocks := 0
	var sd32_sum := 0.0
	var sd32_n := 0
	for by in range(0, h - 16, 16):
		for bx in range(0, w - 16, 16):
			var m := 0.0
			var m2 := 0.0
			for y in 16:
				for x in 16:
					var v := lum[(by + y) * w + bx + x]
					m += v
					m2 += v * v
			m /= 256.0
			var sd := sqrt(maxf(m2 / 256.0 - m * m, 0.0))
			blocks += 1
			if sd > 0.12:
				busy += 1
	for by in range(0, h - 32, 32):
		for bx in range(0, w - 32, 32):
			var m := 0.0
			var m2 := 0.0
			for y in 32:
				for x in 32:
					var v := lum[(by + y) * w + bx + x]
					m += v
					m2 += v * v
			m /= 1024.0
			sd32_sum += sqrt(maxf(m2 / 1024.0 - m * m, 0.0))
			sd32_n += 1
	# palette : histogramme de teintes (12 classes) des pixels suffisamment saturés et lumineux ; exposition
	var hist := PackedInt32Array()
	hist.resize(12)
	var colored := 0
	var over := 0
	var crushed := 0
	var sat_sum := 0.0
	for i in w * h:
		var c := Color8(rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2])
		if lum[i] > 0.97:
			over += 1
		if lum[i] < 0.02:
			crushed += 1
		if c.s > 0.18 and c.v > 0.12:
			hist[int(c.h * 12.0) % 12] += 1
			colored += 1
			sat_sum += c.s
	var sorted := Array(hist)
	sorted.sort()
	var top3 := 0
	for k in 3:
		top3 += int(sorted[11 - k])
	return {
		"density": grad,
		"busy_blocks": float(busy) / maxi(blocks, 1),
		"local_contrast": sd32_sum / maxi(sd32_n, 1),
		"palette_coherence": float(top3) / maxi(colored, 1),
		"mean_saturation": sat_sum / maxi(colored, 1),
		"colored_fraction": float(colored) / (w * h),
		"overexposed": float(over) / (w * h),
		"crushed": float(crushed) / (w * h),
		"mean_luminance": _mean(lum),
	}


static func _mean(a: PackedFloat32Array) -> float:
	var s := 0.0
	for v in a:
		s += v
	return s / maxi(a.size(), 1)


## Autocorrélation spatiale des hauteurs (indice de Moran I) : poids 1 entre volumes dont les centres sont à moins de `radius`.
## ~0 : hauteurs indépendantes (distribution uniforme) ; > 0 : voisins semblables, donc masses cohérentes.
static func moran(points: PackedVector2Array, values: Array, radius := 12.0) -> float:
	var n := points.size()
	if n < 4:
		return 0.0
	var m := 0.0
	for v in values:
		m += float(v)
	m /= n
	var num := 0.0
	var den := 0.0
	var w_sum := 0.0
	for i in n:
		den += pow(float(values[i]) - m, 2.0)
		for j in n:
			if i != j and points[i].distance_to(points[j]) < radius:
				num += (float(values[i]) - m) * (float(values[j]) - m)
				w_sum += 1.0
	if den <= 0.0 or w_sum <= 0.0:
		return 0.0
	return (n / w_sum) * num / den


## Indice de Clark-Evans (informatif : des lots en rangées sont réguliers par construction, il ne mesure pas des « masses ») : distance moyenne au plus proche voisin / valeur attendue d'une distribution aléatoire de même densité.
static func clark_evans(points: PackedVector2Array, area: float) -> float:
	var n := points.size()
	if n < 3 or area <= 0.0:
		return 1.0
	var sum := 0.0
	for i in n:
		var best := INF
		for j in n:
			if i != j:
				best = minf(best, points[i].distance_to(points[j]))
		sum += best
	return (sum / n) / (0.5 / sqrt(n / area))


## Espace négatif : part des cellules du couloir (rectangle autour du parcours) qui ne sont ni sous un volume ni sur la chaussée.
static func open_ratio(rects: Array, region: Rect2, skip: Callable, step := 1.0) -> float:
	var total := 0
	var open := 0
	var x := region.position.x
	while x < region.end.x:
		var z := region.position.y
		while z < region.end.y:
			if skip.is_valid() and skip.call(x, z):
				z += step
				continue
			total += 1
			var covered := false
			for r in rects:
				if (r as Rect2).grow(1.5).has_point(Vector2(x, z)):
					covered = true
					break
			if not covered:
				open += 1
			z += step
		x += step
	return float(open) / maxi(total, 1)


## Évalue un dictionnaire de métriques : renvoie {clé: "ok"/"échec"} pour toutes les clés ayant un seuil.
static func judge(m: Dictionary) -> Dictionary:
	var out := {}
	for k in THRESHOLDS:
		if not m.has(k):
			continue
		var t: Dictionary = THRESHOLDS[k]
		var v := float(m[k])
		var ok := true
		if t.has("min") and v < float(t["min"]):
			ok = false
		if t.has("max") and v > float(t["max"]):
			ok = false
		out[k] = "ok" if ok else "échec"
	return out
