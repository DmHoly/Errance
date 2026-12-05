shader_type spatial;
render_mode diffuse_burley;
// Terrain : le matériau est choisi par texel depuis une carte de types (1 texel = 1 cellule d'1 unité). Les frontières sont déformées
// par un bruit quantifié sur la grille de texels, tramées (herbe/terre/sable) ou cernées (pavés). Les pentes raides basculent en roche
// (projection selon l'axe horizontal dominant), avec une frange tramée herbe/roche : talus et falaises sans découpe de cellules.

uniform sampler2D kind_map : filter_nearest, repeat_disable;
uniform vec2 map_size = vec2(32.0);
uniform float texel_density = 32.0;
uniform float warp_amount = 0.38;
uniform float cobble_outline = 0.6;
uniform float rock_slope_start = 0.34;
uniform float rock_slope_full = 0.52;

uniform sampler2D alb0 : source_color, filter_nearest_mipmap, repeat_enable;   // herbe
uniform sampler2D alb1 : source_color, filter_nearest_mipmap, repeat_enable;   // terre
uniform sampler2D alb2 : source_color, filter_nearest_mipmap, repeat_enable;   // sable
uniform sampler2D alb3 : source_color, filter_nearest_mipmap, repeat_enable;   // pavés
uniform sampler2D alb4 : source_color, filter_nearest_mipmap, repeat_enable;   // herbe sèche
uniform sampler2D alb5 : source_color, filter_nearest_mipmap, repeat_enable;   // roche
uniform sampler2D nrm0 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm1 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm2 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm3 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D nrm4 : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform vec4 uv_scale = vec4(0.5, 1.0, 1.0, 1.0);    // 1 / taille monde : herbe, terre, sable, pavés
uniform float uv_scale4 = 0.5;
uniform float uv_scale5 = 1.0;

varying vec3 lpos;
varying vec3 lnorm;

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
	lpos = VERTEX;
	lnorm = NORMAL;
}

void fragment() {
	vec2 w = lpos.xz;
	vec2 px = floor(w * texel_density);
	vec2 p = (px + 0.5) / texel_density;
	float dither = fract(52.9829189 * fract(dot(px, vec2(0.06711056, 0.00583715))));

	float slope = 1.0 - normalize(lnorm).y;
	float rock_t = smoothstep(rock_slope_start, rock_slope_full, slope + (vnoise(p * 3.0) - 0.5) * 0.08);
	if (rock_t > dither * 0.9 + 0.05) {
		// projection de la roche : axe horizontal dominant
		vec3 n = normalize(lnorm);
		vec2 ruv = abs(n.x) > abs(n.z) ? vec2(lpos.z, -lpos.y) : vec2(lpos.x, -lpos.y);
		vec3 rock = texture(alb5, ruv * uv_scale5).rgb;
		float top = smoothstep(0.55, 0.8, n.y);                       // replat éclairé : un peu plus clair
		ALBEDO = rock * COLOR.rgb * (0.92 + 0.12 * top);
		ROUGHNESS = 1.0;
	} else {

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
		if (near_other && k != 3) {
			int other = (n0 != k) ? n0 : ((n1 != k) ? n1 : ((n2 != k) ? n2 : n3));
			if (other != 3 && dither < 0.42) shown = other;
		}
		vec3 col = albedo_of(shown, w);
		vec3 nm = normal_of(shown, w);
		if (k == 3 && near_other) col *= cobble_outline;
		if (k != 3 && (n0 == 3 || n1 == 3 || n2 == 3 || n3 == 3)) col *= 0.84;
		ALBEDO = col * COLOR.rgb;
		NORMAL_MAP = nm;
		ROUGHNESS = 1.0;
		SPECULAR = 0.15;
	}
}
