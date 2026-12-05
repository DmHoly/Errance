shader_type spatial;
render_mode cull_disabled;
// Matériau de personnage : billboard sur l'axe vertical, filtrage Nearest, alpha scissor. Éclairé par le soleil et les lumières locales
// avec une normale mi-verticale, mi-orientée vers la caméra (volume plausible pour un sprite plat), plus un plancher d'ambiance
// pour que le héros ne s'éteigne pas dans l'ombre et un léger liseré de lumière chaude côté soleil (détache la silhouette).

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform float ambient_floor : hint_range(0.0, 0.6) = 0.16;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.25;
uniform float facing : hint_range(0.0, 1.0) = 0.55;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 world = origin + right * VERTEX.x * sx + vec3(0.0, VERTEX.y * sy, 0.0);
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	vec3 toward_cam = normalize(vec3(INV_VIEW_MATRIX[2].x, 0.0, INV_VIEW_MATRIX[2].z));
	vec3 n = normalize(mix(vec3(0.0, 1.0, 0.0), toward_cam, facing));
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(n, 0.0)).xyz);
}

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
	EMISSION = c.rgb * ambient_floor;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// liseré : pixels proches du bord de la cellule alpha
	vec2 px = 1.0 / vec2(textureSize(albedo_tex, 0));
	float a_up = texture(albedo_tex, UV + vec2(0.0, -px.y)).a;
	float a_l = texture(albedo_tex, UV + vec2(-px.x, 0.0)).a;
	float edge = (1.0 - a_up) + (1.0 - a_l);
	EMISSION += vec3(1.0, 0.86, 0.62) * clamp(edge, 0.0, 1.0) * rim_strength * 0.25;
}
