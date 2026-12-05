shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// Eau pixel art : ondulations quantifiées sur la grille de texels, teinte selon la profondeur, écume sur les rives.

uniform vec4 shallow_color : source_color = vec4(0.22, 0.62, 0.66, 0.78);
uniform vec4 deep_color : source_color = vec4(0.05, 0.2, 0.38, 0.94);
uniform vec4 foam_color : source_color = vec4(0.9, 0.98, 1.0, 1.0);
uniform float texel_density = 32.0;      // texels par unité du monde (convention globale du projet)
uniform float depth_fade = 1.1;          // profondeur (unités) pour atteindre la teinte profonde
uniform float foam_width = 0.22;
uniform float flow_speed = 0.35;
uniform float sparkle = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = floor(world_pos.xz * texel_density) / texel_density;
	float t = TIME * flow_speed;
	float w = vnoise(p * 1.6 + vec2(t, t * .6)) * .6 + vnoise(p * 3.7 - vec2(t * .8, t)) * .4;

	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float thickness = max(0.0, -view.z + VERTEX.z);          // distance eau -> fond, le long du rayon de vue
	float d = clamp(thickness / depth_fade, 0.0, 1.0);

	vec4 col = mix(shallow_color, deep_color, floor(d * 5.0) / 5.0);   // 5 paliers : aplats de pixel art
	col.rgb += (w - 0.5) * 0.10;
	float crest = step(0.78, w);
	col.rgb = mix(col.rgb, shallow_color.rgb * 1.6, crest * 0.5);
	float shore = 1.0 - smoothstep(0.0, foam_width, thickness + (w - 0.5) * 0.08);
	shore = step(0.5, shore);
	col = mix(col, foam_color, shore);

	ALBEDO = col.rgb;
	ALPHA = col.a;
	ROUGHNESS = 0.08;
	SPECULAR = 0.9;
	METALLIC = 0.0;
	float spark = step(0.965, vnoise(p * 7.0 + vec2(t * 2.0, -t * 1.3)));
	EMISSION = vec3(spark) * sparkle * 0.9;
}
