shader_type spatial;
render_mode cull_disabled;
// Touffes et fleurs : sprite pixel art en billboard sur l'axe vertical, balancé par le vent (la base reste fixe).

global uniform vec3 hd2d_camera_pos;
global uniform vec3 hd2d_focus_pos;                       // point suivi par la caméra (le personnage)
uniform bool occluder_fade = false;                       // vrai pour la canopée : se dissout quand elle masque le personnage
uniform float occluder_inner = 2.4;
uniform float occluder_outer = 5.0;
varying float line_fade;                      // position de la caméra HD-2D (mise à jour par HD2DCamera)
uniform float fade_near_start = 4.0;                      // en deçà : le feuillage disparaît (tramé) pour ne jamais boucher la vue
uniform float fade_near_end = 8.5;
varying float cam_d;

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform vec2 atlas_scale = vec2(1.0, 1.0);
uniform vec2 atlas_offset = vec2(0.0);
uniform float sprite_h = 0.55;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.4;
uniform vec2 wind_dir = vec2(1.0, 0.35);
uniform float leaf_glow : hint_range(0.0, 0.5) = 0.0;   // translucidité : les feuilles à l'ombre ne tombent pas au noir

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 center = origin + vec3(0.0, sprite_h * 0.5, 0.0);
	cam_d = distance(center, hd2d_camera_pos);
	line_fade = 1.0;
	if (occluder_fade && center.y > hd2d_focus_pos.y + 1.2) {
		vec3 seg = hd2d_focus_pos - hd2d_camera_pos;
		float t = dot(center - hd2d_camera_pos, seg) / dot(seg, seg);
		if (t > 0.0 && t < 0.97) {
			line_fade = smoothstep(occluder_inner, occluder_outer, distance(center, hd2d_camera_pos + seg * t));
		}
	}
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
	float fade = min(smoothstep(fade_near_start, fade_near_end, cam_d), line_fade);
	ivec2 bp = ivec2(FRAGCOORD.xy) & ivec2(3);
	float th = (float((bp.x * 5 + bp.y * 3 + (bp.x ^ bp.y) * 7) % 16) + 0.5) / 16.0;
	if (th >= fade) discard;
	ALBEDO = c.rgb * COLOR.rgb;
	EMISSION = ALBEDO * leaf_glow;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
