shader_type spatial;
render_mode diffuse_burley/*@RM*/;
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
global uniform float hd2d_occ_strength;
global uniform vec2 hd2d_occ_radii;
varying vec3 wpos;
varying float seed;
varying vec3 wnorm;
varying vec3 lpos;

float h13(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	seed = MODEL_MATRIX[3].x * 7.13 + MODEL_MATRIX[3].z * 3.31;
	lpos = VERTEX;
	UV *= length(MODEL_MATRIX[0].xyz);          // densité de texels constante quelle que soit l'échelle de l'instance
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float occlusion_visibility(vec3 p) {
	vec3 seg = hd2d_focus_pos - hd2d_camera_pos;
	float t = dot(p - hd2d_camera_pos, seg) / dot(seg, seg);
	float t_gate = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.88, 0.97, t));
	float h_gate = smoothstep(hd2d_focus_pos.y + 0.6, hd2d_focus_pos.y + 2.4, p.y);
	float line = smoothstep(hd2d_occ_radii.x * 0.45, hd2d_occ_radii.y * 0.5, distance(p, hd2d_camera_pos + seg * t));
	return 1.0 - (1.0 - line) * h_gate * t_gate * hd2d_occ_strength;
}

void fragment() {
	float fade = occlusion_visibility(wpos);
	//@ALPHA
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
