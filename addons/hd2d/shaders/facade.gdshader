shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Façade procédurale multi-variantes. Les paramètres viennent des SOMMETS (maillage assemblé par HD2DMeshBatch) :
//   COLOR     : teinte du mur (variante 11 : couleur d'émission)
//   CUSTOM0.x : graine du bâtiment      CUSTOM0.y : hauteur du sommet de façade (les fenêtres s'arrêtent sous le toit)
//   CUSTOM0.z : variante + 16 * palette CUSTOM0.w : largeur d'une travée
// Variantes : 0 baies percées · 1 bandeaux · 2 meurtrières brutalistes · 3 tôle et volets · 4 habitat (balcons) · 5 mur-rideau
//             10 métal brut (modules) · 11 bande émissive (devantures, passerelles) · 12 métal sombre (conduits)
// Palettes : 0 sodium · 1 turquoise · 2 blanc chaud / sodium · 3 vert acide / rouge. Tout est quantifié sur la grille de texels du monde.

global uniform float hd2d_emission_boost;

uniform sampler2D wall_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D wall_nrm : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform sampler2D metal_tex : source_color, filter_nearest_mipmap, repeat_enable;
uniform float wall_scale = 1.0;
uniform float floor_h = 1.3;
uniform float ground_h = 1.9;
uniform float lit_ratio : hint_range(0.0, 1.0) = 0.32;
uniform float window_energy = 1.25;
uniform float wetness : hint_range(0.0, 1.0) = 0.6;
uniform float bounce_glow : hint_range(0.0, 1.0) = 0.22;     // lumière rebondie du sol sodium sur les rez-de-chaussée

varying vec3 wpos;
varying vec3 wnrm;
varying vec4 wcol;
varying vec4 wcus;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

vec3 window_color(int pal, float h) {
	if (pal == 1) {            // turquoise
		if (h < 0.55) return vec3(0.2, 0.95, 0.85);
		if (h < 0.8) return vec3(0.8, 0.95, 1.0);
		if (h < 0.93) return vec3(1.0, 0.56, 0.16);
		return vec3(1.0, 0.25, 0.18);
	}
	if (pal == 2) {            // blanc chaud / sodium
		if (h < 0.5) return vec3(1.0, 0.8, 0.52);
		if (h < 0.85) return vec3(1.0, 0.56, 0.16);
		if (h < 0.95) return vec3(0.8, 0.9, 1.0);
		return vec3(0.2, 0.95, 0.85);
	}
	if (pal == 3) {            // vert acide / rouge
		if (h < 0.4) return vec3(0.62, 1.0, 0.25);
		if (h < 0.65) return vec3(1.0, 0.28, 0.2);
		if (h < 0.85) return vec3(0.2, 0.95, 0.85);
		return vec3(1.0, 0.6, 0.2);
	}
	if (h < 0.55) return vec3(1.0, 0.56, 0.16);              // sodium
	if (h < 0.75) return vec3(1.0, 0.78, 0.5);
	if (h < 0.92) return vec3(0.22, 0.95, 0.85);
	return vec3(1.0, 0.25, 0.18);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wcol = COLOR;
	wcus = CUSTOM0;
}

void fragment() {
	float seed = wcus.x;
	float top_y = wcus.y;
	int code = int(wcus.z + 0.5);
	int pal = code / 16;
	int variant = code - pal * 16;
	float bay = max(wcus.w, 0.6);
	vec3 alb = vec3(0.1);
	vec3 emit = vec3(0.0);
	float rough = 0.85;
	float metal = 0.0;
	vec3 nrm = vec3(0.5, 0.5, 1.0);

	vec2 t = vec2(-wnrm.z, wnrm.x);
	vec2 uv = vec2(dot(wpos.xz, t), wpos.y);
	if (wnrm.y > 0.5) uv = wpos.xz;
	uv = floor(uv * 32.0) / 32.0;

	if (variant == 11) {                                 // bande émissive
		alb = vec3(0.04);
		// panneau lumineux (vitrine, bandeau) : dégradé vertical, montants sombres, scintillement par cases, intensité contenue pour garder la teinte
		float cell = floor(uv.x * 2.0);
		float mull = step(0.9, fract(uv.x * 2.0));
		float grad = 0.65 + 0.35 * smoothstep(0.0, 1.0, fract(uv.y * 0.8 + hash(vec2(cell, seed)) * 3.0));
		float dim = 0.7 + 0.3 * step(0.35, hash(vec2(cell, seed + 4.0)));
		emit = wcol.rgb * window_energy * 0.95 * grad * dim * (1.0 - mull * 0.85) * hd2d_emission_boost;
		rough = 0.4;
	} else if (variant >= 10 || wnrm.y > 0.5) {          // métal brut, toits, conduits
		vec3 m = texture(metal_tex, uv * wall_scale).rgb;
		alb = m * (variant == 12 ? vec3(0.45) : wcol.rgb * 0.8);
		float grime = vnoise(uv * 3.0 + seed * 5.0);
		alb *= 0.75 + 0.35 * grime;
		rough = variant == 12 ? 0.45 : 0.6;
		metal = variant == 12 ? 0.7 : 0.4;
		if (wnrm.y > 0.5) {
			// toit : joints de dalle, petites flaques de pluie sombres et brillantes
			float pud = step(0.72, vnoise(uv * 0.9 + seed * 3.0));
			alb *= mix(1.0, 0.5, pud);
			rough = mix(rough, 0.08, pud);
		}
	} else {
		bool use_metal = hash(vec2(seed, 7.0)) > 0.72 || variant == 3;
		vec3 wall = use_metal ? texture(metal_tex, uv * wall_scale).rgb * 0.8 : texture(wall_tex, uv * wall_scale).rgb;
		alb = wall * wcol.rgb;
		nrm = texture(wall_nrm, uv * wall_scale).rgb;
		float fy = uv.y - ground_h;
		float f = floor(fy / floor_h);
		float ly = fy - f * floor_h;
		float bx = floor(uv.x / bay);
		float lx = uv.x - bx * bay;
		float bayid = bx + seed * 13.0;
		// structure d'occupation : étages éteints ou chargés, quartiers de fenêtres allumées (pas de bruit blanc)
		float floor_use = hash(vec2(f, seed * 3.0));
		float cluster = vnoise(vec2(bx * 0.45, f * 0.6) + seed * 4.0);
		float p_lit = lit_ratio * (floor_use < 0.18 ? 0.1 : (floor_use > 0.8 ? 1.9 : 1.0)) * (0.35 + 1.3 * cluster);
		bool in_wall = uv.y > ground_h && uv.y < top_y - 0.5;
		if (in_wall) {
			float wx0 = 0.32; float wx1 = bay - 0.32; float wy0 = 0.34; float wy1 = floor_h - 0.3;
			bool has = true;
			bool frame_only = false;
			if (variant == 1) { wx0 = 0.05; wx1 = bay - 0.05; wy0 = 0.3; wy1 = floor_h - 0.3; }
			else if (variant == 2) { wx0 = bay * 0.5 - 0.08; wx1 = bay * 0.5 + 0.08; wy0 = 0.2; wy1 = floor_h - 0.2; }
			else if (variant == 3) { wx0 = bay * 0.5 - 0.22; wx1 = bay * 0.5 + 0.22; wy0 = 0.42; wy1 = 0.85; has = hash(vec2(bayid, f + 31.0)) < 0.4; }
			else if (variant == 4) { wx0 = 0.4; wx1 = bay - 0.4; wy0 = 0.38; wy1 = floor_h - 0.22; }
			else if (variant == 5) { wx0 = 0.04; wx1 = bay - 0.04; wy0 = 0.04; wy1 = floor_h - 0.04; }
			bool inside = has && lx > wx0 && lx < wx1 && ly > wy0 && ly < wy1;
			if (variant == 4 && ly < 0.1) alb = mix(alb, vec3(0.12), 0.7);                 // dalle de balcon
			if (variant == 4 && ly > 0.1 && ly < 0.42 && hash(vec2(f, seed + 9.0)) > 0.45 && !inside) alb = mix(alb, vec3(0.05, 0.06, 0.07), 0.55);   // garde-corps
			if (variant != 5 && ly < 0.08) alb *= 0.72;                                      // bandeau saillant
			if (inside) {
				float mull = variant == 1 ? 0.03 : (variant == 5 ? 0.03 : 0.032);
				bool frame = lx < wx0 + mull || lx > wx1 - mull || ly < wy0 + mull || ly > wy1 - mull;
				if (variant == 1 && fract(bx * 0.5) < 0.5 && abs(lx - bay * 0.5) < 0.016) frame = true;
				if (variant == 0 && abs(lx - bay * 0.5) < 0.016) frame = true;
				if (variant == 5 && abs(lx - bay * 0.5) < 0.012) frame = true;
				if (frame) {
					alb = vec3(0.07, 0.08, 0.09); rough = 0.5; metal = 0.6;
				} else {
					float seg = variant == 1 ? floor(bx / 3.0) : bx;
					bool lit = hash(vec2(seg + seed * 13.0, f)) < p_lit;
					float st = floor(TIME / 7.0);
					if (hash(vec2(seg + st, f + seed)) < 0.025) lit = !lit;
					vec3 c = window_color(pal, hash(vec2(f * 1.7 + seed * 3.0, floor(seg * 0.5))));
					float shade = 0.55 + 0.45 * smoothstep(wy0, wy1, ly);
					bool blind = hash(vec2(seg, f + 77.0)) < 0.3 && ly < wy0 + (wy1 - wy0) * 0.5;     // store à demi baissé
					alb = lit ? c * 0.16 : vec3(0.025, 0.035, 0.045);
					emit = (lit && !blind) ? c * shade * window_energy * hd2d_emission_boost : (lit ? c * 0.25 * window_energy * hd2d_emission_boost : vec3(0.0));
					rough = lit ? 0.4 : 0.06;
					metal = lit ? 0.0 : 0.3;
				}
			}
		}
		if (uv.y <= ground_h) {                                                               // rez-de-chaussée
			float shop = step(0.4, hash(vec2(bx, seed + 3.0)));
			if (lx > 0.16 && lx < bay - 0.16 && uv.y > 0.26 && uv.y < ground_h - 0.35) {
				int sp = (pal + int(hash(vec2(bx, seed)) * 3.0)) % 4;
				vec3 sc = window_color(sp, hash(vec2(bx + 9.0, seed)));
				bool lit = shop > 0.5;
				alb = lit ? sc * 0.2 : texture(metal_tex, uv * wall_scale).rgb * 0.55;
				emit = lit ? sc * window_energy * 0.75 * hd2d_emission_boost * (0.5 + 0.5 * smoothstep(0.26, ground_h - 0.35, uv.y)) : vec3(0.0);
				metal = lit ? 0.0 : 0.7;
				rough = lit ? 0.4 : 0.5;
			}
		}
		// salissures : coulures sous les ouvertures, base mouillée, taches larges (basse fréquence)
		float streak = vnoise(vec2(uv.x * 4.0 + seed * 3.0, 0.0)) * smoothstep(0.55, 0.0, fract(fy / floor_h));
		alb *= 1.0 - 0.28 * streak;
		alb *= 0.82 + 0.3 * vnoise(uv * 0.35 + seed * 7.0);
		float low = smoothstep(1.1, 0.0, uv.y);
		alb *= 1.0 - 0.4 * low;
		rough = mix(rough, 0.3, low * wetness);
		// lumière rebondie du sol (sodium) sur les surfaces verticales basses : donne du volume aux façades sans lampe supplémentaire
		emit += alb * vec3(1.0, 0.55, 0.22) * bounce_glow * smoothstep(7.0, 0.0, uv.y) * hd2d_emission_boost * 0.6;
	}
	ALBEDO = alb;
	EMISSION = emit;
	ROUGHNESS = rough;
	METALLIC = metal;
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 0.8;
}
