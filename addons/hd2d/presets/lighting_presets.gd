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
			p.sun_color = Color("ffb98a"); p.sun_energy = 1.25; p.sun_elevation_deg = 12.0; p.sun_azimuth_deg = -80.0
			p.ambient_color = Color("b0a0c8"); p.ambient_energy = 0.55
			p.sky_top = Color("5b6cae"); p.sky_horizon = Color("ffc9a0"); p.fog_color = Color("f0c8b4"); p.volumetric_albedo = Color("ffd8c0")
			p.volumetric_fog_energy = 1.8; p.emission_boost = 1.0
		"dusk":
			p.sun_color = Color("ff8a4c"); p.sun_energy = 1.1; p.sun_elevation_deg = 9.0; p.sun_azimuth_deg = 95.0
			p.ambient_color = Color("8a78b8"); p.ambient_energy = 0.5; p.local_lights = 0.55
			p.sky_top = Color("3c3c7c"); p.sky_horizon = Color("e8a888"); p.fog_color = Color("c89484"); p.volumetric_albedo = Color("ffc0a0")
			p.volumetric_fog_energy = 2.0; p.emission_boost = 1.4
		"night":
			p.sun_color = Color("9cb4ff"); p.sun_energy = 0.5; p.sun_elevation_deg = 42.0; p.sun_azimuth_deg = 140.0
			p.ambient_color = Color("3c4e98"); p.ambient_energy = 0.8; p.local_lights = 1.0
			p.sky_top = Color("070b24"); p.sky_horizon = Color("1c2858"); p.fog_color = Color("1a2450"); p.volumetric_albedo = Color("6078c8")
			p.volumetric_fog_energy = 1.4; p.emission_boost = 2.6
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
