@tool
class_name HD2DLightingPresets
extends RefCounted
## Presets d'éclairage réutilisables. Ils décrivent une ambiance, indépendamment du biome : un biome peut imposer sa teinte
## de brouillard ou de ciel par-dessus (voir HD2DBiomeProfile.tint_lighting).

static func make(id: String) -> HD2DLightingProfile:
	var p := HD2DLightingProfile.new()
	p.profile_name = id
	match id:
		"day":
			pass
		"dawn":
			p.sun_color = Color("ffc08c"); p.sun_energy = 1.2; p.sun_elevation_deg = 11.0; p.sun_azimuth_deg = -70.0
			p.ambient_color = Color("9a90c0"); p.ambient_energy = 0.55
			p.sky_top = Color("6478b4"); p.sky_horizon = Color("f6c8a8"); p.fog_color = Color("e4c4b4"); p.volumetric_albedo = Color("ffd8c0")
			p.volumetric_fog_energy = 1.4; p.emission_boost = 1.0
		"dusk":
			p.sun_color = Color("ff9a58"); p.sun_energy = 1.6; p.sun_elevation_deg = 8.0; p.sun_azimuth_deg = 70.0
			p.ambient_color = Color("7a70b0"); p.ambient_energy = 0.66; p.local_lights = 0.6
			p.sky_top = Color("34386e"); p.sky_horizon = Color("f0a888"); p.fog_color = Color("b48ca0"); p.volumetric_albedo = Color("ffb898")
			p.volumetric_fog_energy = 1.3; p.emission_boost = 1.4
		"night":
			p.sun_color = Color("9cb8ff"); p.sun_energy = 0.55; p.sun_elevation_deg = 40.0; p.sun_azimuth_deg = -50.0
			p.ambient_color = Color("34469a"); p.ambient_energy = 0.7; p.local_lights = 1.0
			p.sky_top = Color("0a1030"); p.sky_horizon = Color("27386c"); p.fog_color = Color("202c60"); p.volumetric_albedo = Color("6078c8")
			p.volumetric_fog_energy = 1.0; p.emission_boost = 2.4
		"forest":
			p.sun_color = Color("fff0c8"); p.sun_energy = 1.7; p.sun_elevation_deg = 54.0; p.sun_azimuth_deg = -32.0
			p.ambient_color = Color("5c8a78"); p.ambient_energy = 0.5; p.shadow_opacity = 0.96
			p.sky_top = Color("4a7aa8"); p.sky_horizon = Color("c8dcc8"); p.fog_color = Color("82a890"); p.volumetric_albedo = Color("fff0cc")
			p.volumetric_fog_energy = 1.0; p.sun_volumetric_energy = 4.5; p.emission_boost = 0.6
		"forest_golden":
			p.sun_color = Color("ffb868"); p.sun_energy = 2.8; p.sun_elevation_deg = 22.0; p.sun_azimuth_deg = -58.0
			p.ambient_color = Color("6a7aa0"); p.ambient_energy = 0.5; p.local_lights = 0.4; p.shadow_opacity = 0.96
			p.sky_top = Color("5a78b0"); p.sky_horizon = Color("f0c898"); p.fog_color = Color("a89478"); p.volumetric_albedo = Color("ffc890")
			p.volumetric_fog_energy = 1.1; p.sun_volumetric_energy = 5.0; p.emission_boost = 1.0
		"forest_night":
			p.sun_color = Color("a8c0ff"); p.sun_energy = 0.7; p.sun_elevation_deg = 40.0; p.sun_azimuth_deg = -40.0
			p.ambient_color = Color("2c4478"); p.ambient_energy = 0.75; p.local_lights = 1.0
			p.sky_top = Color("070c24"); p.sky_horizon = Color("1c2a52"); p.fog_color = Color("16223c"); p.volumetric_albedo = Color("5a78b8")
			p.volumetric_fog_energy = 1.0; p.sun_volumetric_energy = 2.2; p.emission_boost = 2.4
		"cyber_night":
			# métropole nocturne : lune froide très faible, ambiance gris-vert sombre, brume polluée chauffée par le sodium
			p.sun_color = Color("8fb4c8"); p.sun_energy = 0.5; p.sun_elevation_deg = 38.0; p.sun_azimuth_deg = 25.0
			p.ambient_color = Color("34464a"); p.ambient_energy = 0.8; p.local_lights = 1.0; p.shadow_opacity = 0.9
			p.sky_top = Color("04070a"); p.sky_horizon = Color("1d2a2e"); p.fog_color = Color("2a261e"); p.volumetric_albedo = Color("ffb070")
			p.volumetric_fog_energy = 1.0; p.sun_volumetric_energy = 0.6; p.emission_boost = 1.7
		"cyber_dusk":
			p.sun_color = Color("ff8a44"); p.sun_energy = 1.0; p.sun_elevation_deg = 7.0; p.sun_azimuth_deg = -78.0
			p.ambient_color = Color("48504c"); p.ambient_energy = 0.55; p.local_lights = 0.8; p.shadow_opacity = 0.9
			p.sky_top = Color("1c2228"); p.sky_horizon = Color("a8806a"); p.fog_color = Color("4a4640"); p.volumetric_albedo = Color("d8b890")
			p.volumetric_fog_energy = 0.6; p.sun_volumetric_energy = 0.35; p.emission_boost = 1.2
		"cyber_day":
			# jour de smog : ciel plombé, béton gris, néons presque invisibles
			p.sun_color = Color("d8d0b8"); p.sun_energy = 0.95; p.sun_elevation_deg = 48.0; p.sun_azimuth_deg = -40.0
			p.ambient_color = Color("8a8c88"); p.ambient_energy = 0.75; p.local_lights = 0.25; p.shadow_opacity = 0.85
			p.sky_top = Color("7e8482"); p.sky_horizon = Color("b8b4a2"); p.fog_color = Color("9a9884"); p.volumetric_albedo = Color("c8c0a8")
			p.volumetric_fog_energy = 0.8; p.sun_volumetric_energy = 1.0; p.emission_boost = 0.7
		"interior":
			p.sun_energy = 0.0; p.sun_shadows = false
			p.ambient_color = Color("c8a880"); p.ambient_energy = 0.9; p.local_lights = 1.0
			p.sky_top = Color("1a1410"); p.sky_horizon = Color("2a2018"); p.fog_color = Color("2a2018"); p.emission_boost = 1.5
		"cave":
			p.sun_energy = 0.0; p.sun_shadows = false
			p.ambient_color = Color("384868"); p.ambient_energy = 0.5; p.local_lights = 1.0
			p.sky_top = Color("04060c"); p.sky_horizon = Color("0a1020"); p.fog_color = Color("0c1424"); p.volumetric_albedo = Color("4a68a8")
			p.volumetric_fog_energy = 1.6; p.emission_boost = 3.0
		"industrial":
			p.sun_color = Color("ffd8a0"); p.sun_energy = 0.9; p.sun_elevation_deg = 28.0; p.sun_azimuth_deg = -60.0
			p.ambient_color = Color("8c8478"); p.ambient_energy = 0.6; p.local_lights = 0.6
			p.sky_top = Color("6c6258"); p.sky_horizon = Color("b4a48c"); p.fog_color = Color("a09078"); p.volumetric_albedo = Color("c8b090")
			p.volumetric_fog_energy = 2.4; p.emission_boost = 1.6
		"futuristic":
			p.sun_color = Color("a8e8ff"); p.sun_energy = 0.7; p.sun_elevation_deg = 35.0; p.sun_azimuth_deg = 30.0
			p.ambient_color = Color("5878c8"); p.ambient_energy = 0.6; p.local_lights = 1.0
			p.sky_top = Color("0a1030"); p.sky_horizon = Color("3868b8"); p.fog_color = Color("3050a0"); p.volumetric_albedo = Color("58a8ff")
			p.volumetric_fog_energy = 1.6; p.emission_boost = 2.8
		_:
			push_warning("HD2DLightingPresets: preset inconnu '%s', retour au jour" % id)
	return p


static func ids() -> PackedStringArray:
	return PackedStringArray(["day", "dawn", "dusk", "night", "interior", "cave", "industrial", "futuristic"])


## Cycle jour/nuit : (heure, preset). L'interpolation se fait entre points voisins, circulairement sur 24 h.
static func day_cycle() -> Array:
	return [[0.0, "night"], [5.0, "night"], [6.5, "dawn"], [9.0, "day"], [16.0, "day"], [18.5, "dusk"], [20.0, "night"], [24.0, "night"]]


static func at_hour(hour: float, cache: Dictionary) -> HD2DLightingProfile:
	var keys := day_cycle()
	hour = fposmod(hour, 24.0)
	for i in range(keys.size() - 1):
		var h0: float = keys[i][0]
		var h1: float = keys[i + 1][0]
		if hour >= h0 and hour <= h1:
			var a: HD2DLightingProfile = cache.get(keys[i][1])
			if a == null:
				a = make(keys[i][1]); cache[keys[i][1]] = a
			var b: HD2DLightingProfile = cache.get(keys[i + 1][1])
			if b == null:
				b = make(keys[i + 1][1]); cache[keys[i + 1][1]] = b
			var t := 0.0 if h1 == h0 else (hour - h0) / (h1 - h0)
			return HD2DLightingProfile.blend(a, b, smoothstep(0.0, 1.0, t))
	return make("day")
