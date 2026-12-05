shader_type spatial;
render_mode diffuse_burley;
// Dessus de terrain : un seul matériau qui choisit la texture par texel depuis une carte de types (1 texel = 1 cellule).
// Les frontières sont déformées par un bruit quantifié sur la grille de texels et tramées (herbe/terre/sable) ou cernées
// d'un liseré sombre (pavés) : plus de découpe rectangulaire entre matériaux.

uniform sampler2D kind_map : filter_nearest, repeat_disable;
uniform vec2 map_size = vec2(32.0);
uniform float texel_density = 32.0;
uniform float warp_amount = 0.38;
uniform float cobble_outline = 0.55;

uniform sampler2D alb0 : source_color, filter_nearest_mipmap, repeat_enable;   // herbe
uniform sampler2D alb1 : source_color, filter_nearest_mipmap, repeat_enable;   // terre
uniform sampler2D alb2 : source_color, filter_nearest_mipmap, repeat_enable;   // sable
uniform sampler2D alb3 : source_color, filter_nearest_mipmap, repeat_enable;   // pavés
uniform sampler2D alb4 : source_color, filter_nearest_mipmap, repeat_enable;   // herbe sèche
uniform sampler2D nrm0 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm1 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm2 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm3 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm4 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform vec4 uv_scale = vec4(0.5, 1.0, 1.0, 1.0);    // 1 / taille monde : herbe, terre, sable, pavés
uniform float uv_scale4 = 0.5;

varying vec2 lpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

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

vec3 albedo_of(int k, vec2 w) {
	if (k == 1) return texture(alb1, w * uv_scale.y).rgb;
	if (k == 2) return texture(alb2, w * uv_scale.z).rgb;
	if (k == 3) return texture(alb3, w * uv_scale.w).rgb;
	if (k == 4) return texture(alb4, w * uv_scale4).rgb;
	return texture(alb0, w * uv_scale.x).rgb;
}

vec3 normal_of(int k, vec2 w) {
	if (k == 1) return texture(nrm1, w * uv_scale.y).rgb;
	if (k == 2) return texture(nrm2, w * uv_scale.z).rgb;
	if (k == 3) return texture(nrm3, w * uv_scale.w).rgb;
	if (k == 4) return texture(nrm4, w * uv_scale4).rgb;
	return texture(nrm0, w * uv_scale.x).rgb;
}

void vertex() {
	lpos = VERTEX.xz;
}

void fragment() {
	vec2 px = floor(lpos * texel_density);
	vec2 p = (px + 0.5) / texel_density;
	vec2 warp = (vec2(vnoise(p * 1.7 + 3.1), vnoise(p * 1.7 + 17.3)) - 0.5) * warp_amount
			+ (vec2(vnoise(p * 6.0 + 5.0), vnoise(p * 6.0 + 41.0)) - 0.5) * warp_amount * 0.35;
	vec2 q = p + warp;
	int k = kind_at(q);
	float r = 0.12;
	int n0 = kind_at(q + vec2(r, 0.0));
	int n1 = kind_at(q + vec2(-r, 0.0));
	int n2 = kind_at(q + vec2(0.0, r));
	int n3 = kind_at(q + vec2(0.0, -r));
	bool near_other = (n0 != k) || (n1 != k) || (n2 != k) || (n3 != k);
	int shown = k;
	float dither = fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));
	if (near_other && k != 3) {
		int other = (n0 != k) ? n0 : ((n1 != k) ? n1 : ((n2 != k) ? n2 : n3));
		if (other != 3 && dither < 0.42) shown = other;
	}
	vec3 col = albedo_of(shown, lpos);
	vec3 nm = normal_of(shown, lpos);
	if (k == 3 && near_other) col *= cobble_outline;
	if (k != 3 && (n0 == 3 || n1 == 3 || n2 == 3 || n3 == 3)) col *= 0.82;      // ombre portée du liseré de pierres
	ALBEDO = col * COLOR.rgb;
	NORMAL_MAP = nm;
	ROUGHNESS = 0.95;
}
