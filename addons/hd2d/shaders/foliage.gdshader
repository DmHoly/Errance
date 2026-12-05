shader_type spatial;
render_mode cull_disabled;
// Touffes et fleurs : sprite pixel art en billboard sur l'axe vertical, balancé par le vent (la base reste fixe).

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec2 atlas_scale = vec2(1.0, 1.0);
uniform vec2 atlas_offset = vec2(0.0);
uniform float sprite_h = 0.55;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.4;
uniform vec2 wind_dir = vec2(1.0, 0.35);

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	// billboard vertical : l'axe droit de la caméra, l'axe haut du monde
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 world = origin + right * VERTEX.x * s + vec3(0.0, VERTEX.y * s, 0.0);
	float h = clamp(VERTEX.y / sprite_h, 0.0, 1.0);
	float phase = origin.x * 0.9 + origin.z * 0.7;
	float sway = sin(TIME * wind_speed + phase) + 0.5 * sin(TIME * wind_speed * 2.3 + phase * 1.7);
	world.xz += wind_dir * sway * wind_strength * h * h * s;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec4 c = texture(albedo_tex, UV * atlas_scale + atlas_offset);
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
