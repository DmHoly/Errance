shader_type spatial;
render_mode cull_disabled/*@RM*/;
// Feuillage, touffes et fleurs : sprite pixel art en billboard sur l'axe vertical, balancé par le vent (la base reste fixe).
// Modèle gabarit : HD2DVegetationMaterials remplace les marqueurs RM et ALPHA selon le mode de transparence choisi
// (scissor, hash, a2c, opaque) pour pouvoir comparer les méthodes sans dupliquer le shader.

global uniform vec3 hd2d_camera_pos;
global uniform vec3 hd2d_focus_pos;                       // point suivi par la caméra (le personnage)
global uniform float hd2d_occ_strength;                   // 0..1, lissé par HD2DOcclusionManager
global uniform vec2 hd2d_occ_radii;                       // rayon intérieur (invisible) / extérieur (opaque) du tube d'occultation

uniform sampler2D albedo_tex : source_color, filter_nearest, repeat_disable;
uniform float sprite_h = 0.55;
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.4;
uniform vec2 wind_dir = vec2(1.0, 0.35);
uniform bool occluder_fade = false;                       // vrai pour la canopée : se dissout quand elle masque le personnage
uniform float fade_near_start = 3.0;                      // en deçà : le feuillage disparaît pour ne jamais boucher l'objectif
uniform float fade_near_end = 6.0;
uniform float tint : hint_range(0.0, 1.5) = 0.74;         // réduit la surexposition des feuillages
uniform float max_albedo : hint_range(0.2, 1.0) = 0.74;
uniform float normal_bulge : hint_range(0.0, 1.0) = 0.65; // normale bombée : l'amas s'éclaire comme un volume, pas comme un carton plat
uniform float transmission : hint_range(0.0, 1.0) = 0.35; // lumière traversant les feuilles (BACKLIGHT)
uniform vec3 transmission_tint : source_color = vec3(0.95, 1.0, 0.55);
uniform float leaf_glow : hint_range(0.0, 0.3) = 0.03;

varying float cam_d;
varying vec3 wpos;
varying float seed;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	seed = origin.x * 7.13 + origin.z * 3.31 + origin.y * 5.7;
	cam_d = distance(origin + vec3(0.0, sprite_h * 0.5, 0.0), hd2d_camera_pos);
	// billboard vertical : l'axe droit de la caméra, l'axe haut du monde
	vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
	float s = length(MODEL_MATRIX[0].xyz);
	vec3 world = origin + right * VERTEX.x * s + vec3(0.0, VERTEX.y * s, 0.0);
	float h = clamp(VERTEX.y / sprite_h, 0.0, 1.0);
	float phase = origin.x * 0.9 + origin.z * 0.7;
	float sway = sin(TIME * wind_speed + phase) + 0.5 * sin(TIME * wind_speed * 2.3 + phase * 1.7);
	world.xz += wind_dir * sway * wind_strength * h * h * s;
	wpos = world;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

// Visibilité 0..1 vis-à-vis du tube d'occultation caméra -> personnage ; progressive (distance au rayon, hauteur, position le long du rayon).
float occlusion_visibility(vec3 p) {
	vec3 seg = hd2d_focus_pos - hd2d_camera_pos;
	float t = dot(p - hd2d_camera_pos, seg) / dot(seg, seg);
	float t_gate = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.88, 0.97, t));
	float h_gate = smoothstep(hd2d_focus_pos.y - 0.7, hd2d_focus_pos.y + 0.5, p.y);
	float line = smoothstep(hd2d_occ_radii.x, hd2d_occ_radii.y, distance(p, hd2d_camera_pos + seg * t));
	return 1.0 - (1.0 - line) * h_gate * t_gate * hd2d_occ_strength;
}

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	float fade = smoothstep(fade_near_start, fade_near_end, cam_d);
	if (occluder_fade) {
		fade = min(fade, occlusion_visibility(wpos));
	}
	//@ALPHA
	ALBEDO = min(c.rgb * COLOR.rgb * tint, vec3(max_albedo));
	vec3 bulge = normalize(vec3((UV.x - 0.5) * 1.8, (0.5 - UV.y) * 1.8, 1.0));
	NORMAL = normalize(mix(NORMAL, bulge, normal_bulge));
	BACKLIGHT = ALBEDO * transmission * transmission_tint;
	EMISSION = ALBEDO * leaf_glow;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
