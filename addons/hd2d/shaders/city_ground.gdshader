shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Sol urbain mouillé : matériau choisi par cellule (carte de types), flaques dont le contour est quantifié sur la grille de texels
// (pixel art net, pas de bords lissés), ondes de pluie animées par pas, rugosité réduite sur le mouillé pour les reflets SSR.
//   0 bitume  1 trottoir  2 béton de place  3 caillebotis

uniform sampler2D kind_map : filter_nearest, repeat_disable;
uniform vec2 map_size = vec2(64.0);
uniform sampler2D alb0 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb1 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb2 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D alb3 : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm0 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm1 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm2 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm3 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform vec4 uv_scale = vec4(0.5, 1.0, 1.0, 1.0);     // 1 / taille monde : bitume, trottoir, béton, caillebotis
uniform float texel_density = 32.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.7;   // part de sol mouillé (rugosité réduite partout) 
uniform float puddle_amount : hint_range(0.0, 1.0) = 0.42;
uniform float puddle_scale = 0.16;
uniform sampler2D path_tex : filter_nearest, repeat_disable;
uniform float street_half = 3.0;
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

void vertex() { lpos = VERTEX; }

void fragment() {
	vec2 w = lpos.xz;
	vec2 q = floor(w * texel_density) / texel_density;            // grille de texels du monde
	int k = kind_at(w);
	vec3 alb;
	vec3 nrm;
	if (k == 1) { alb = texture(alb1, w * uv_scale.y).rgb; nrm = texture(nrm1, w * uv_scale.y).rgb; }
	else if (k == 2) { alb = texture(alb2, w * uv_scale.z).rgb; nrm = texture(nrm2, w * uv_scale.z).rgb; }
	else if (k == 3) { alb = texture(alb3, w * uv_scale.w).rgb; nrm = texture(nrm3, w * uv_scale.w).rgb; }
	else { alb = texture(alb0, w * uv_scale.x).rgb; nrm = texture(nrm0, w * uv_scale.x).rgb; }

	// marquage routier : axe en tirets, lignes de rive, bordure de trottoir claire ; peint par texel, usé par le bruit
	if (k == 0 && w.y > 0.0 && w.y < map_size.y) {
		float px = texelFetch(path_tex, ivec2(0, clamp(int(q.y * 10.0), 0, int(map_size.y * 10.0) - 1)), 0).r;
		float dx = q.x - px;
		float worn = step(0.28, vnoise(q * 1.7));
		bool centre = abs(dx) < 0.07 && fract(q.y / 1.8) < 0.55;
		bool edge = abs(abs(dx) - (street_half - 0.35)) < 0.05;
		if (centre) alb = mix(alb, vec3(0.62, 0.48, 0.16), worn);
		else if (edge) alb = mix(alb, vec3(0.5, 0.52, 0.5), worn * 0.8);
	}
	// flaques : champ lent seuillé, évalué sur la grille de texels -> contours en escalier ; plus rares sur trottoir, aucune sur caillebotis
	float field = vnoise(q * puddle_scale + 3.7) * 0.7 + vnoise(q * puddle_scale * 3.1) * 0.3;
	float thr = 1.0 - puddle_amount * (k == 1 ? 0.55 : (k == 3 ? 0.0 : 1.0));
	float puddle = step(thr, field);
	float edge = step(thr - 0.035, field) - puddle;                // anneau humide autour de la flaque
	alb *= mix(1.0, 0.62, edge * 0.8);

	float rough = mix(0.82, 0.38, wetness);
	float spec = 0.5;
	vec3 emit = vec3(0.0);
	vec3 n_use = nrm;
	if (puddle > 0.5) {
		alb *= 0.42;
		rough = 0.04;
		spec = 1.0;
		n_use = vec3(0.5, 0.5, 1.0);                                // surface d'eau plane
		// ondes : une cellule de 1 unité = une goutte à phase aléatoire, anneau d'un texel qui s'étend puis s'efface
		vec2 cell = floor(w);
		float t = fract(TIME * 0.8 + hash(cell));
		float r = t * 0.48;
		float d = length((w - cell) - vec2(0.5));
		float ring = step(abs(d - r), 1.0 / texel_density) * (1.0 - t) * step(0.55, hash(cell + 7.0));
		emit = vec3(0.55, 0.7, 0.78) * ring * ripple_strength * 0.35;
	}
	ALBEDO = alb;
	NORMAL_MAP = n_use;
	NORMAL_MAP_DEPTH = puddle > 0.5 ? 0.0 : 1.0;
	ROUGHNESS = rough;
	SPECULAR = spec;
	EMISSION = emit;
}
