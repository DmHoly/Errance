shader_type spatial;
// Écorce et roche moussues : texture pixel art d'origine, plus mousse posée par plaques sur les faces tournées vers le haut et à la base
// (hauteur locale). La mousse est quantifiée sur une grille de texels du monde (2 teintes), donc reste du pixel art stable.

uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float uv_scale = 1.0;
uniform vec3 moss_a : source_color = vec3(0.12, 0.24, 0.12);
uniform vec3 moss_b : source_color = vec3(0.24, 0.40, 0.18);
uniform float moss_up = 1.1;
uniform float moss_low = 0.7;
uniform float moss_height = 1.4;
uniform float moss_bias = -0.2;
uniform float darken = 1.0;
global uniform vec3 hd2d_camera_pos;
global uniform vec3 hd2d_focus_pos;
uniform float occluder_inner = 0.9;               // tronc et branches au-dessus de la tête du héros se dissolvent quand ils le masquent
uniform float occluder_outer = 2.4;
varying vec3 wpos;
varying vec3 wnorm;
varying vec3 lpos;

float h13(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	lpos = VERTEX;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (wpos.y > hd2d_focus_pos.y + 1.0) {
		vec3 seg = hd2d_focus_pos - hd2d_camera_pos;
		float t = dot(wpos - hd2d_camera_pos, seg) / dot(seg, seg);
		if (t > 0.0 && t < 0.97) {
			float f = smoothstep(occluder_inner, occluder_outer, distance(wpos, hd2d_camera_pos + seg * t));
			ivec2 bp = ivec2(FRAGCOORD.xy) & ivec2(3);
			float th = (float((bp.x * 5 + bp.y * 3 + (bp.x ^ bp.y) * 7) % 16) + 0.5) / 16.0;
			if (th >= f) discard;
		}
	}
	vec3 c = texture(albedo_tex, UV * uv_scale).rgb * darken;
	float patch = h13(floor(lpos * 4.0)) - 0.5;
	float fine = h13(floor(lpos * 14.0)) - 0.5;
	float m = wnorm.y * moss_up + (1.0 - smoothstep(0.0, moss_height, lpos.y)) * moss_low + patch * 0.55 + fine * 0.3 + moss_bias;
	if (m > 0.55) {
		c = fine > 0.1 ? moss_b : moss_a;
	}
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.05;
}
