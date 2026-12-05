@tool
class_name HD2DRenderProfile
extends HD2DProfile
## Réglages de post-traitement. Chaque champ correspond directement à une propriété de Environment ou de CameraAttributesPractical
## (le nom de la propriété Godot est indiqué en commentaire). Le vignettage est le seul effet non natif (shader canvas_item léger).

@export var profile_name := "cinematic_hd2d"

@export_group("Glow (Environment.glow_*)")
@export var glow_enabled := true
@export_range(0.0, 8.0, 0.01) var glow_intensity := 0.55        ## glow_intensity
@export_range(0.0, 1.0, 0.01) var glow_bloom := 0.02           ## glow_bloom : part de l'image qui rayonne en plus du seuil
@export_range(0.0, 4.0, 0.01) var glow_hdr_threshold := 1.1    ## glow_hdr_threshold : luminance à partir de laquelle un pixel rayonne
@export_range(0.0, 4.0, 0.01) var glow_hdr_scale := 1.2        ## glow_hdr_scale

@export_group("Réflexions écran (Environment.ssr_*)")
@export var ssr_enabled := false                                  ## sols mouillés, vitres, métal : reflète ce qui est à l'écran
@export_range(8, 256, 1) var ssr_max_steps := 64
@export_range(0.0, 4.0, 0.01) var ssr_fade_in := 0.15
@export_range(0.0, 8.0, 0.01) var ssr_fade_out := 2.0
@export_range(0.01, 4.0, 0.01) var ssr_depth_tolerance := 0.2

@export_group("SSAO (Environment.ssao_*)")
@export var ssao_enabled := true
@export_range(0.01, 4.0, 0.01) var ssao_radius := 1.0
@export_range(0.0, 8.0, 0.01) var ssao_intensity := 1.6

@export_group("Profondeur de champ (CameraAttributesPractical)")
@export var dof_enabled := true
@export_range(0.0, 2.0, 0.01) var dof_amount := 0.2             ## dof_blur_amount
@export_range(0.0, 3.0, 0.01) var dof_far_start := 1.35         ## début du flou lointain, en multiples de la distance caméra-cible
@export_range(0.0, 3.0, 0.01) var dof_far_transition := 1.3     ## largeur de la transition lointaine, en multiples de la distance caméra-cible
@export_range(0.0, 1.5, 0.01) var dof_near_end := 0.5          ## fin du flou proche, en multiples de la distance caméra-cible
@export_range(0.0, 3.0, 0.01) var dof_near_transition := 0.4

@export_group("Brouillard")
@export var fog_enabled := true
@export_range(0.0, 0.2, 0.0005) var fog_density := 0.0035        ## fog_density (exponentiel)
@export_range(0.0, 1.0, 0.01) var fog_aerial_perspective := 0.3
@export var volumetric_fog_enabled := true
@export_range(0.0, 0.5, 0.001) var volumetric_fog_density := 0.004
@export_range(-0.9, 0.9, 0.01) var volumetric_fog_anisotropy := 0.55   ## > 0 : faisceaux de lumière face au soleil
@export_range(8.0, 200.0, 1.0) var volumetric_fog_length := 90.0

@export_group("Image finale")
@export_enum("Linear", "Reinhard", "Filmic", "ACES", "AgX") var tonemap_mode := 3
@export_range(0.1, 4.0, 0.01) var exposure := 0.92               ## tonemap_exposure
@export_range(0.5, 2.0, 0.01) var contrast := 1.08              ## adjustment_contrast
@export_range(0.0, 2.0, 0.01) var saturation := 1.0            ## adjustment_saturation
@export_range(0.0, 1.0, 0.01) var vignette := 0.14              ## intensité du vignettage (shader canvas_item)
