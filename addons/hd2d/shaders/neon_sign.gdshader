shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Enseigne néon : la plaque reste sombre (éclairée normalement), seuls les pixels clairs (les tubes) émettent. Clignotement par pas
// (quelques enseignes seulement), face arrière sombre. Pixel art net : filtrage au plus proche.

global uniform float hd2d_emission_boost;

uniform sampler2D sign_tex : source_color, filter_nearest, repeat_disable;
uniform float energy = 3.2;
uniform float flicker : hint_range(0.0, 1.0) = 0.0;
uniform float phase = 0.0;

void fragment() {
	vec4 c = texture(sign_tex, UV);
	float lum = dot(c.rgb, vec3(0.3, 0.59, 0.11));
	float tube = smoothstep(0.32, 0.5, lum);
	float on = 1.0;
	if (flicker > 0.0) {
		float st = floor(TIME * 9.0 + phase);
		float h = fract(sin(st * 12.9898 + phase) * 43758.5453);
		on = h < 0.1 * flicker ? 0.12 : 1.0;
	}
	ALBEDO = FRONT_FACING ? c.rgb * (1.0 - 0.7 * tube) : vec3(0.02);
	EMISSION = FRONT_FACING ? c.rgb * tube * energy * on * hd2d_emission_boost : vec3(0.0);
	ROUGHNESS = 0.7;
}
