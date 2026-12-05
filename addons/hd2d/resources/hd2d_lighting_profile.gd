@tool
class_name HD2DLightingProfile
extends HD2DProfile
## Ambiance lumineuse complète : soleil/lune, ambiance, ciel, brouillard. Les profils se mélangent (voir blend()).

@export var profile_name := "day"
@export_group("Soleil / lune (DirectionalLight3D)")
@export var sun_color := Color("fff0d6")
@export_range(0.0, 8.0, 0.01) var sun_energy := 1.45
@export_range(-90.0, 90.0, 0.5) var sun_elevation_deg := 36.0    ## hauteur au-dessus de l'horizon
@export_range(-180.0, 180.0, 0.5) var sun_azimuth_deg := -48.0
@export var sun_shadows := true
@export_range(0.0, 1.0, 0.01) var shadow_opacity := 0.92
@export_group("Ambiance")
@export var ambient_color := Color("8aa8d4")
@export_range(0.0, 4.0, 0.01) var ambient_energy := 0.5
@export_range(0.0, 3.0, 0.01) var local_lights := 0.0            ## multiplicateur des lumières locales (lanternes, torches) : 0 le jour, 1 la nuit
@export_group("Ciel et brouillard")
@export var sky_top := Color("5b8fd6")
@export var sky_horizon := Color("dbe8f0")
@export var fog_color := Color("c6d6e4")
@export var volumetric_albedo := Color("e8f0ff")
@export_range(0.0, 16.0, 0.01) var sun_volumetric_energy := 1.0     ## diffusion du soleil dans le brouillard volumétrique (rayons de lumière)
@export_range(0.0, 4.0, 0.01) var volumetric_fog_energy := 1.0   ## multiplicateur appliqué à la densité volumétrique du profil de rendu
@export_group("Matériaux émissifs")
@export_range(0.0, 4.0, 0.01) var emission_boost := 0.6          ## multiplicateur des fenêtres/cristaux (plus fort la nuit)


static func blend(a: HD2DLightingProfile, b: HD2DLightingProfile, t: float) -> HD2DLightingProfile:
	var r := HD2DLightingProfile.new()
	r.profile_name = "%s>%s" % [a.profile_name, b.profile_name]
	r.sun_color = a.sun_color.lerp(b.sun_color, t)
	r.sun_energy = lerpf(a.sun_energy, b.sun_energy, t)
	r.sun_elevation_deg = lerpf(a.sun_elevation_deg, b.sun_elevation_deg, t)
	r.sun_azimuth_deg = lerp_angle(deg_to_rad(a.sun_azimuth_deg), deg_to_rad(b.sun_azimuth_deg), t) * 180.0 / PI
	r.sun_shadows = a.sun_shadows if t < 0.5 else b.sun_shadows
	r.shadow_opacity = lerpf(a.shadow_opacity, b.shadow_opacity, t)
	r.sun_volumetric_energy = lerpf(a.sun_volumetric_energy, b.sun_volumetric_energy, t)
	r.ambient_color = a.ambient_color.lerp(b.ambient_color, t)
	r.ambient_energy = lerpf(a.ambient_energy, b.ambient_energy, t)
	r.local_lights = lerpf(a.local_lights, b.local_lights, t)
	r.sky_top = a.sky_top.lerp(b.sky_top, t)
	r.sky_horizon = a.sky_horizon.lerp(b.sky_horizon, t)
	r.fog_color = a.fog_color.lerp(b.fog_color, t)
	r.volumetric_albedo = a.volumetric_albedo.lerp(b.volumetric_albedo, t)
	r.volumetric_fog_energy = lerpf(a.volumetric_fog_energy, b.volumetric_fog_energy, t)
	r.emission_boost = lerpf(a.emission_boost, b.emission_boost, t)
	return r
