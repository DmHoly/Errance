# Errance — framework graphique HD-2D (Godot 4)

Framework de rendu **HD-2D** (esprit Octopath Traveler / Triangle Strategy) : monde 3D simple, textures pixel art basse résolution, personnages en sprites 2D,
éclairage et post-traitement haute définition. Le jeu *Errance* (voir `docs/LORE.md`) s'appuiera dessus ; le framework, lui, est indépendant de l'univers.

![Départ sur le chemin](docs/captures/depart_chemin.png)
![Jour devant la chaumière](docs/captures/jour.png)
![Crépuscule](docs/captures/village_crepuscule.png)
![Nuit](docs/captures/nuit.png)

![Avant / après](docs/captures/comparaison_avant_apres.png)

*Captures réelles du moteur (Godot 4.7.2, Forward+, 1920×1080), produites par `HD2DCapture`.*

## Lancer

Prérequis : Godot 4.7.x (Forward+, Vulkan), Python 3.10+.

```sh
python3 -m venv .venv && .venv/bin/pip install numpy pillow scipy trimesh pytest
(cd tools && ../.venv/bin/python -m asset_factory build)      # régénère textures, meshes GLB, sprites, manifeste
godot --headless --path . --import                              # première fois : importe les GLB
godot --path .                                                  # lance la sandbox
```

Commandes de la sandbox : **ZQSD / WASD / flèches / stick gauche** pour marcher, **+ / −** (ou PageUp/PageDown) pour zoomer,
**T** (maintenu) pour faire avancer l'heure, **F1** pour le panneau de debug (bloom, profondeur de champ, brouillard, lumière, exposition,
inclinaison et distance de la caméra, heure, preset d'éclairage). Le panneau est masqué par défaut et n'apparaît jamais dans les captures.

Captures en ligne de commande : `godot --path . -- --capture=captures --shots=jour:11,nuit:22 --at=20,8`.

## Scène de référence : la forêt

![Forêt, jour](docs/captures/foret_jour.png)
![Forêt, heure dorée, clairière](docs/captures/foret_clairiere.png)
![Forêt, nuit](docs/captures/foret_nuit.png)

![Avant / après : hameau et forêt](docs/captures/comparaison_iter3_iter4.png)

Captures réelles du moteur (1920 × 1080). Arbres : troncs en 3D + feuillage en sprites pixel art multicouches ; lumière filtrée par la canopée.

## Contenu

| Dossier | Rôle |
|---|---|
| `addons/hd2d/` | Le framework : caméra, rendu, éclairage, matériaux, sprites, terrain, shaders, profils (Resources) |
| `tools/asset_factory/` | Génération reproductible de textures, meshes, sprites (Python, hors boucle de rendu) |
| `scenes/sandbox/` | Scène de démonstration (phase 1) |
| `data/manifests/assets.json` | Manifeste : seed, configuration, version du générateur et empreinte de chaque asset |
| `docs/` | `ARCHITECTURE`, `RENDERING`, `ASSET_GUIDELINES`, `ROADMAP`, `TODO`, `CHANGELOG`, `LORE` |

Tests : `.venv/bin/python -m pytest`. Validation des assets : `cd tools && ../.venv/bin/python -m asset_factory validate`.

## Crédits

Les sprites de personnages (`assets/characters/`) ont été générés avec FLUX.2 klein + le LoRA `svntax-dev/pixel_spritesheet_4walk_small_lora_v1`
(provisoires, remplaçables). La musique (`assets/audio/`) vient d'ACE-Step 1.5. Textures et meshes sont procéduraux (Asset Factory).

## Statut

Projet de jeu vidéo en cours de développement (prototype). Le framework HD-2D est stable ; deux biomes servent de bancs d'essai : la forêt (`scenes/forest`) et une ville cyberpunk (`scenes/cyberpunk`). Une scène d'atelier d'art (`scenes/art_lab`) explore la direction artistique d'une ruelle composée à la main ; elle est encore en chantier.
