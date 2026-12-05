# Conventions d'assets

- **Densité** : 32 texels par unité du monde. Un matériau de N px couvre N/32 unités (`world_size` dans `material.json`).
- **Résolutions autorisées** : 16, 32, 64, 128 px, carrées. 64 px pour les grandes surfaces répétées (herbe, terre, sable, colombage) afin de limiter la répétition visible.
- **Palettes** : rampes de 4 à 6 couleurs par matériau, jamais interpolées (`apply_ramp`). Maximum 64 couleurs par albedo (vérifié par `validate`).
- **Pas de textures HD pixelisées** : chaque texture est dessinée à sa résolution réelle.
- **Pixel art structuré, pas du bruit** : lumière unique venant du haut-gauche, amas de pixels (touffes de 3 à 5 brins, cailloux avec reflet et ombre, pierres avec arête claire et joint sombre), dégradés par tramage ordonné (Bayer) uniquement aux transitions, contour sombre sélectif. Le bruit ne sert qu'à décider *où* placer les motifs, jamais à colorer un pixel isolé.
- **Végétation en sprites** (`tools/asset_factory/sprites/vegetation.py`) : volumes éclairés par sphères quantifiées sur une rampe de 6 tons, billboard vertical, ombre portée du soleil par le quad (la transparence est respectée).
- **Transitions de matériaux** : jamais de bord de cellule visible. Le shader `terrain_splat` déforme la frontière (bruit quantifié au texel), la trame (herbe/terre/sable) ou la cerne d'un liseré (pavés).
- **Height maps** : calculées par le générateur à partir de la géométrie du motif (joints, cailloux, strates), pas par conversion en gris de l'albedo. Les normales en dérivent (différences finies, raccord périodique).
- **Meshes** : GLB, ombrage plat, UV en unités du monde, nœuds nommés par matériau (`walls`, `roof`, `base`, `wood`, `glow`, `leaves`, `trunk`). Rochers, arbres, cristaux utilisent un mappage triplanaire.
- **Sprites** : feuilles de cellules régulières, fond transparent, filtrage Nearest, pieds alignés sur le bas (`foot_px`).
- **Reproductibilité** : tout est généré depuis (seed, configuration, version) ; le manifeste `data/manifests/assets.json` en garde la trace et l'empreinte.

## CLI

```sh
cd tools
python -m asset_factory generate texture --type grass --seed 42
python -m asset_factory generate mesh --seed 42
python -m asset_factory generate sprites
python -m asset_factory build --seed 42
python -m asset_factory validate assets
```

Pas encore implémentés : `generate terrain --biome`, `process sprites`, `build --config biome.json` (voir `ROADMAP.md`). La CLI refuse ce qu'elle ne sait pas faire.

## Arbres et feuillage (hybride)

- Tronc, branches, racines : géométrie (`geometry/trees.py`), texture d'écorce 32 px, mousse par shader.
- Feuillage : sprites 96×78 px (conifères 72×52) en trois couches (fond sombre / milieu / avant clairsemé), posés sur les pointes listées dans `<arbre>.json`. Pas de contour noir : l'ombre propre assombrit le bas des amas.
- Assets externes : `python -m asset_factory import sprite fichier.png --name nom --dir foliage --colors 32` ; texture : `import texture fichier.png --name nom --size 32`.
