# Architecture

## Séparation des responsabilités

- **Framework graphique** : `addons/hd2d/` — aucune référence à un univers ou à un niveau précis.
- **Génération d'assets** : `tools/asset_factory/` — Python pur, exécuté en amont ; produit PNG, GLB et JSON.
- **Données** : `data/` (manifeste, plus tard biomes et mondes).
- **Gameplay** : `scenes/` (ici le contrôleur de démonstration `sandbox_player.gd`). Le framework ne dépend jamais des scènes.
- **Outils** : plugin éditeur (`addons/hd2d/plugin.gd`, phase 5) et CLI Python.

Dépendances : `scenes` → `addons/hd2d` → (rien). `tools` → (rien). Le moteur lit les fichiers produits par `tools`, sans jamais l'appeler.

## Composition

Un décor HD-2D est un `Node3D` qui assemble des composants indépendants :

| Composant | Rôle | Configuration |
|---|---|---|
| `HD2DRenderer` | Possède `WorldEnvironment`, soleil/lune, vignettage ; applique les profils | `HD2DRenderProfile`, `HD2DLightingProfile` |
| `HD2DCamera` | Caméra diorama, suivi, zoom, limites, DOF calée sur la cible | `HD2DCameraProfile` |
| `HD2DSprite` + `HD2DSpriteAnimator` | Personnage 2D dans le monde 3D | feuille de sprites 4 directions |
| `HD2DTerrain` | Terrain à cellules (hauteur + matériau), falaises, collision avec rampes de marches | tableaux de hauteurs/types |
| `HD2DMaterials` | Matériaux pixel art depuis `assets/textures/<nom>/` | `material.json` produit par la factory |
| `HD2DProps` | Instancie les GLB avec leurs matériaux, tangentes, collisions | table nœud → matériau |
| `HD2DLightingPresets` | Jour, aube, crépuscule, nuit, intérieur, grotte, industriel, futuriste ; cycle 24 h | — |

Les profils sont des `Resource` éditables dans l'inspecteur et sérialisables en JSON (`HD2DProfile.to_dict / save_json / load_json_into`).

## Décisions

1. **Terrain en cellules d'1 unité** (pas de heightmap lissée) : lisibilité « diorama », falaises nettes, textures pixel alignées sur la grille.
   Les marches de 0,5 unité reçoivent une rampe de collision à 45° pour le `CharacterBody3D`.
2. **Densité de texels globale = 32 px / unité** (`PIXELS_PER_UNIT`, aussi lue par les sprites et par le shader d'eau). Chaque texture déclare sa taille monde dans `material.json` ; les UV des meshes sont exprimées en unités du monde.
3. **Sprite héros : 23 px de haut = 0,72 unité.** Les décors sont dimensionnés en conséquence (maisons à l'échelle 0,72). On ne change pas la taille des pixels pour compenser.
4. **Ombre de sprite par proxy** (Decal radial) : l'ombre réelle d'un billboard est incohérente de côté (`real_shadow` reste disponible, désactivé).
5. **Vignettage = seul effet non natif** (shader canvas léger). Aucune pixelisation globale.
6. **Scène de démonstration décrite en code** (`sandbox.gd`) pour la phase 1 ; elle sera extraite en données (biomes) en phase 4.
7. **Textures lues directement depuis les PNG** : voir `RENDERING.md`.
