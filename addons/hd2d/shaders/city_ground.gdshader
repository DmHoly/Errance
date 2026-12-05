shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Sol urbain mouillé. Matériau par cellule (carte de types), puis deux cartes peintes par le générateur :
//   mark_map : marquages et usure (RGB = peinture, A = couverture), 16 px par unité
//   wet_map  : propension à retenir l'eau (caniveaux, creux, grilles d'évacuation, pieds de mur), 4 px par unité
// Les flaques sont un champ de bruit SEUILLÉ + biaisé par wet_map, évalué sur la grille de texels : contours en escalier, localisés là où l'eau
// s'accumule réellement. Les ondulations de pluie sont irrégulières (centre, période, rayon, anneaux multiples variables par cellule).
//   0 bitume  1 trottoir  2 béton de place  3 caillebotis

uniform sampler2D kind_map : filter_nearest, repeat_disable;
uniform sampler2D mark_map : filter_nearest, repeat_disable;
uniform sampler2D wet_map : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(64.0);
uniform sampler2D alb0 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb1 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb2 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb3 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm0 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm1 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm2 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm3 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D path_tex : filter_nearest, repeat_disable;
uniform vec4 uv_scale = vec4(0.5, 1.0, 1.0, 1.0);
uniform float street_half = 3.0;
uniform float texel_density = 32.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.3;
uniform float puddle_scale = 0.16;
uniform float ripple_strength : hint_range(0.0, 1.0) = 0.6;

varying vec3 lpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

int kind_at(vec2 w) {
	vec2 c = clamp(floor(w), vec2(0.0), map_size - 1.0);
	return int(texelFetch(kind_map, ivec2(c), 0).r * 255.0 + 0.5);
}

// Une couche d'impacts de pluie. Cellules de `cell` unités ; une partie seulement porte un impact ; chacun a son centre, sa période, son rayon final.
float ripple_layer(vec2 q, float cell, float seed_off, float thick_texels) {
	vec2 g = q / cell;
	vec2 c = floor(g);
	float h0 = hash(c + seed_off);
	if (h0 < 0.5) return 0.0;
	vec2 ctr = (c + vec2(0.15 + 0.7 * hash(c + 11.0 + seed_off), 0.15 + 0.7 * hash(c + 23.0 + seed_off))) * cell;
	float period = mix(0.6, 2.1, hash(c + 5.0 + seed_off));
	float t = fract(TIME / period + hash(c + 37.0 + seed_off));
	float rmax = mix(0.18, 0.55, hash(c + 41.0 + seed_off)) * cell;
	float d = length(q - ctr);
	float th = thick_texels / texel_density;
	float ring = step(abs(d - rmax * t), th);
	float ring2 = step(abs(d - rmax * t * 0.62), th) * step(0.3, t) * step(0.4, hash(c + 53.0));
	float dot_ = step(d, 1.2 / texel_density) * step(t, 0.12);
	return (ring + 0.55 * ring2 + dot_) * pow(1.0 - t, 1.6);
}

void vertex() { lpos = VERTEX; }

void fragment() {
	vec2 w = lpos.xz;
	vec2 q = floor(w * texel_density) / texel_density;
	int k = kind_at(w);
	vec3 alb;
	vec3 nrm;
	if (k == 1) { alb = texture(alb1, w * uv_scale.y).rgb; nrm = texture(nrm1, w * uv_scale.y).rgb; }
	else if (k == 2) { alb = texture(alb2, w * uv_scale.z).rgb; nrm = texture(nrm2, w * uv_scale.z).rgb; }
	else if (k == 3) { alb = texture(alb3, w * uv_scale.w).rgb; nrm = texture(nrm3, w * uv_scale.w).rgb; }
	else { alb = texture(alb0, w * uv_scale.x).rgb; nrm = texture(nrm0, w * uv_scale.x).rgb; }

	// marquage de la chaussée (axe en tirets, lignes de rive) : tracé analytique, usé par le bruit
	if (k == 0 && w.y > 0.0 && w.y < map_size.y) {
		float px = texelFetch(path_tex, ivec2(0, clamp(int(q.y * 10.0), 0, int(map_size.y * 10.0) - 1)), 0).r;
		float dx = q.x - px;
		float worn = step(0.3, vnoise(q * 1.7));
		bool centre = abs(dx) < 0.07 && fract(q.y / 1.8) < 0.55;
		bool edge = abs(abs(dx) - (street_half - 0.35)) < 0.05;
		if (centre) alb = mix(alb, vec3(0.62, 0.48, 0.16), worn);
		else if (edge) alb = mix(alb, vec3(0.5, 0.52, 0.5), worn * 0.8);
	}
	// marquages, taches et usure peints par le générateur
	vec4 mk = texture(mark_map, w / map_size);
	alb = mix(alb, mk.rgb, mk.a);

	float bias = texture(wet_map, w / map_size).r;
	float patch = vnoise(q * 0.12 + 7.0);                                          // plaques humides de grande taille : rugosité qui varie
	float field = vnoise(q * puddle_scale + 3.7) * 0.7 + vnoise(q * puddle_scale * 3.1) * 0.3;
	float kf = (k == 1 ? 0.55 : (k == 3 ? 0.0 : 1.0));
	float thr = 1.0 - (puddle_amount + bias * 0.55) * kf;
	float puddle = step(thr, field);
	float edge_ring = step(thr - 0.035, field) - puddle;
	alb *= mix(1.0, 0.62, edge_ring * 0.8);

	float rough = mix(0.84, 0.36, wetness * (0.55 + 0.45 * patch) + bias * 0.25);
	rough = clamp(rough + (1.0 - mk.a * 0.0) * 0.0, 0.05, 1.0);
	float spec = 0.5;
	vec3 emit = vec3(0.0);
	vec3 n_use = nrm;
	float n_depth = 1.0;
	float ripple = 0.0;
	if (puddle > 0.5) {
		alb *= 0.42;
		rough = 0.04;
		spec = 1.0;
		n_use = vec3(0.5, 0.5, 1.0);
		n_depth = 0.0;
		ripple = max(ripple_layer(q, 0.9, 0.0, 1.0), ripple_layer(q, 1.7, 40.0, 1.4));
	} else if (wetness > 0.2 && k != 3) {
		ripple = 0.5 * ripple_layer(q, 1.3, 90.0, 0.7);                              // gouttes isolées sur le sol mouillé hors flaque
	}
	emit = vec3(0.55, 0.7, 0.78) * ripple * ripple_strength * 0.32;
	ALBEDO = alb;
	NORMAL_MAP = n_use;
	NORMAL_MAP_DEPTH = n_depth;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = emit;
}
