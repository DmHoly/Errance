# Rendu HD-2D : correspondance avec Godot

Renderer : **Forward+** (Vulkan). Version : Godot 4.7.2 (API vérifiée avec `--dump-extension-api`).

## HD2DRenderProfile → propriétés natives

| Champ | Propriété Godot | Unité / sens |
|---|---|---|
| `glow_intensity`, `glow_bloom`, `glow_hdr_threshold`, `glow_hdr_scale` | `Environment.glow_*` (mode Screen) | luminance linéaire ; seuil 1.0 = blanc |
| `ssao_radius`, `ssao_intensity` | `Environment.ssao_*` | unités du monde |
| `dof_*` | `CameraAttributesPractical.dof_blur_*` | multiples de la distance caméra-cible (le héros reste net) |
| `fog_density`, `fog_aerial_perspective` | `Environment.fog_*` | densité exponentielle |
| `volumetric_fog_*` | `Environment.volumetric_fog_*` | densité, anisotropie (>0 : faisceaux face au soleil), portée |
| `tonemap_mode`, `exposure`, `contrast`, `saturation` | `tonemap_*`, `adjustment_*` | ACES par défaut |
| `vignette` | shader `vignette.gdshader` | 0 à 1 |

Le brouillard n'affecte pas le ciel (`fog_sky_affect = 0`) : le ciel garde ses propres couleurs.

## Éclairage

`HD2DLightingProfile` : `DirectionalLight3D` (couleur, énergie, élévation, azimut, ombres 4 cascades), ambiance (`Environment.ambient_light_*`),
ciel procédural, brouillard, et `local_lights` (0 le jour, 1 la nuit) qui pilote les lumières locales enregistrées via `register_local_light`.
`emission_boost` pilote les matériaux émissifs (fenêtres, lanternes, cristaux). Le cycle jour/nuit interpole les presets (`HD2DLightingPresets.day_cycle`).

## Textures

- Filtrage `NEAREST_WITH_MIPMAPS` (option `HD2DMaterials.mipmaps`). À la distance de jeu les textures sont agrandies : le mip 0 domine, les mips n'agissent qu'au loin.
- Canaux : albedo, normal (OpenGL, calculée depuis une height map analytique), roughness, height, emission, metallic (selon le matériau).
- **Import** : les PNG sont décodés par `Image.load` puis `ImageTexture`, pour garantir un rendu sans compression VRAM (la compression ruine le pixel art et l'import automatique d'un PNG utilisé en 3D bascule en VRAM compressé). Limite connue : un export du jeu devra inclure ces PNG comme fichiers bruts ou fixer des réglages d'import explicites (voir `TODO.md`).
- Les GLB sont importés normalement (`godot --headless --import`) ; les tangentes sont régénérées au chargement (`HD2DProps.with_tangents`).

## Eau

`water.gdshader` : ondulations quantifiées sur la grille de texels, teinte par paliers selon la profondeur (depth texture), écume sur les rives, éclats. `FogVolume` localisé au-dessus de la mare.

## Performances (mesurées)

1920×1080, V-Sync actif, RX 9070 XT (RADV), sandbox complète (ombres 4 cascades, SSAO, glow, brouillard volumétrique, DOF, ~27 lumières) : **239 FPS, 4,2 ms/image**.
C'est une mesure sur une seule machine, sans profil de qualité inférieur ni test CPU séparé (voir `TODO.md`).
