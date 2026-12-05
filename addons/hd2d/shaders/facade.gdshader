shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Façade modulaire : le mur est une texture pixel art (béton ou tôle), les ouvertures sont posées sur une grille d'étages/travées et
// quantifiées sur les texels du monde. Chaque fenêtre est allumée ou éteinte par hachage (graine par bâtiment) ; la couleur d'une fenêtre
// allumée vient d'une palette industrielle (sodium dominant, turquoise, blanc froid, rouge rare). Rez-de-chaussée : vitrines et rideaux métalliques.
// Les toits reçoivent la tôle. Les temps d'allumage/extinction sont par pas : aucun scintillement continu.

global uniform float hd2d_emission_boost;

uniform sampler2D wall_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D wall_nrm : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D metal_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float wall_scale = 1.0;
instance uniform vec3 base_tint : source_color = vec3(1.0);
uniform vec2 bay = vec2(1.4, 1.3);                  // largeur de travée, hauteur d'étage (unités)
uniform float ground_h = 1.9;
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.32;
uniform float window_energy = 1.25;
uniform float wetness : hint_range(0.0, 1.0) = 0.6;
instance uniform float seed = 0.0;
instance uniform float top_y = 12.0;

varying vec3 wpos;
varying vec3 wnrm;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec3 window_color(float h) {
	if (h < 0.52) return vec3(1.0, 0.56, 0.16);         // sodium
	if (h < 0.72) return vec3(1.0, 0.78, 0.5);          // blanc chaud
	if (h < 0.9) return vec3(0.22, 0.95, 0.85);         // turquoise
	if (h < 0.97) return vec3(0.8, 0.9, 1.0);           // blanc froid
	return vec3(1.0, 0.25, 0.18);                       // rouge rare
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 alb;
	vec3 emit = vec3(0.0);
	float rough = 0.85;
	float metal = 0.0;
	vec3 nrm = vec3(0.5, 0.5, 1.0);
	if (wnrm.y > 0.5) {                                  // toit : tôle sombre
		vec2 q = floor(wpos.xz * 32.0) / 32.0;
		alb = texture(metal_tex, q * wall_scale).rgb * 0.55;
		rough = 0.6;
	} else {
		vec2 t = vec2(-wnrm.z, wnrm.x);
		vec2 uv = vec2(dot(wpos.xz, t), wpos.y);
		uv = floor(uv * 32.0) / 32.0;                    // grille de texels
		alb = texture(wall_tex, uv * wall_scale).rgb * base_tint;
		nrm = texture(wall_nrm, uv * wall_scale).rgb;
		vec2 cell = floor(uv / bay);
		float cy = floor((uv.y - ground_h) / bay.y);
		vec2 loc = vec2(uv.x - cell.x * bay.x, uv.y - (ground_h + cy * bay.y));
		float bayid = cell.x + seed * 13.0;
		// étages : bandeau saillant sous chaque plancher
		if (uv.y > ground_h && loc.y < 0.1) alb *= 0.72;
		if (uv.y > ground_h && uv.y < top_y - 0.6) {
			vec2 wl = vec2(0.32, 0.34);                      // marge de la fenêtre dans la travée / l'étage
			vec2 we = vec2(bay.x - 0.32, bay.y - 0.3);
			if (loc.x > wl.x && loc.x < we.x && loc.y > wl.y && loc.y < we.y) {
				bool frame = loc.x < wl.x + 0.032 || loc.x > we.x - 0.032 || loc.y < wl.y + 0.032 || loc.y > we.y - 0.032 || abs(loc.x - bay.x * 0.5) < 0.016;
				float hw = hash(vec2(bayid, cy) + seed);
				if (frame) {
					alb = vec3(0.07, 0.08, 0.09);
					rough = 0.5;
					metal = 0.6;
				} else {
					bool lit = hw < lit_ratio;
					// quelques fenêtres changent d'état, par pas de 7 s
					float step_t = floor(TIME / 7.0);
					if (hash(vec2(bayid + step_t, cy)) < 0.03) lit = !lit;
					vec3 c = window_color(hash(vec2(cy, bayid) + 5.0 * seed));
					float shade = 0.6 + 0.4 * smoothstep(wl.y, we.y, loc.y);   // dégradé intérieur : plus clair en haut
					alb = lit ? c * 0.18 : vec3(0.025, 0.035, 0.045);
					emit = lit ? c * shade * window_energy * hd2d_emission_boost : vec3(0.0);
					rough = lit ? 0.4 : 0.06;                // verre éteint : reflète
					metal = lit ? 0.0 : 0.3;
				}
			}
		} else if (uv.y <= ground_h) {                       // rez-de-chaussée : vitrines et rideaux
			float shop = step(0.45, hash(vec2(cell.x, seed)));
			if (loc.x > 0.18 && loc.x < bay.x - 0.18 && uv.y > 0.28 && uv.y < ground_h - 0.35) {
				vec3 sc = window_color(hash(vec2(cell.x + 9.0, seed)));
				bool lit = shop > 0.5;
				alb = lit ? sc * 0.2 : texture(metal_tex, uv * wall_scale).rgb * 0.6;       // vitrine allumée ou rideau métallique fermé
				emit = lit ? sc * window_energy * 0.7 * hd2d_emission_boost * (0.55 + 0.45 * smoothstep(0.28, ground_h - 0.35, uv.y)) : vec3(0.0);
				metal = lit ? 0.0 : 0.7;
				rough = lit ? 0.4 : 0.5;
			}
		}
		// salissures : coulures sombres verticales sous les fenêtres, mur mouillé et sale à la base
		float streak = vnoise(vec2(uv.x * 4.0 + seed * 3.0, 0.0)) * smoothstep(0.55, 0.0, fract(uv.y / bay.y));
		alb *= 1.0 - 0.28 * streak;
		float low = smoothstep(1.1, 0.0, uv.y);
		alb *= 1.0 - 0.4 * low;
		rough = mix(rough, 0.3, low * wetness);
	}
	ALBEDO = alb;
	EMISSION = emit;
	ROUGHNESS = rough;
	METALLIC = metal;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.8;
}
