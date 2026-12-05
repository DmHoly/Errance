# Changelog

## 0.4.0 — Scène de référence « forêt » (rupture de direction artistique)

- Nouvelle scène principale `scenes/forest/forest.tscn` (l'ancien hameau reste dans `scenes/sandbox`) : forêt dense, sentier sinueux, deux gradins de relief, clairière de jeu (foyer, lanterne, panneau), trois plans (premier plan flou, plan net, fond noyé de brume).
- Arbres hybrides : troncs, branches et racines en **géométrie 3D** (`asset_factory/geometry/trees.py`, 7 familles dont chêne, hêtre, bouleau, pin, tordu, mort ; JSON des pointes de branches) + feuillage en **sprites pixel art à trois couches** (`sprites/foliage.py`), sans contour noir.
- Écorce/roche moussues (`bark_moss.gdshader`, mousse quantifiée sur la grille de texels), textures `moss_floor`, `leaf_litter`, `bark`, `birch_bark`.
- Lumière forestière : presets `forest`, `forest_golden`, `forest_night` ; ombres de feuillage (les sprites projettent), rayons du soleil dans le brouillard volumétrique (`sun_volumetric_energy`), poussières et spores, volumes de brume localisés.
- Lisibilité : la canopée et les branches qui masquent le personnage se dissolvent par tramage (`hd2d_camera_pos` / `hd2d_focus_pos`, uniformes globaux).
- Import d'assets externes : `python -m asset_factory import texture|sprite ...` (réduction au plus proche voisin, palette limitée, provenance « external » au manifeste).
- Tests : 23.

## 0.3.0 — Sophistication artistique de l'environnement

- Terrain : heightfield continu (`HD2DTerrain.setup(w, d, res, heights)`, collision incluse), terrasses, talus, affleurements, mare, replats ; la roche apparaît d'elle-même sur les pentes (shader `terrain_splat`).
- Textures : pavés irréguliers (formes, tailles, orientations, fissures, teintes, mousse), herbe plus calme.
- Végétation : chênes, bouleaux, saule, épicéas, arbres morts, roseaux, buissons à baies, souches ; troncs irréguliers, racines, branches visibles ; bosquets composés.
- Composition : puits, réserve de bois, banc, table, panneau, potager, clôtures, chemins secondaires, arbres d'avant-plan.
- Personnage : contours noirs adoucis (`asset_factory process soften-outline`), cape rouge, shader de sprite dédié (plancher d'ambiance, liseré).
- Correctif : erreur de parsing/shader qui laissait la fenêtre vide.

## 0.2.0 — Direction artistique
- Scène de référence composée à la main (premier plan, plan intermédiaire, arrière-plan) à la place de la sandbox générique ; carte 48 x 56 avec terrasses étagées, chaumière, clôture, tonneaux, caisses, lanternes.
- Caméra plus cinématographique : inclinaison 22°, FOV 24°, distance 16.
- Textures refaites en pixel art structuré (herbe, terre, sable, pavés, falaise) ; palettes plus sourdes.
- Shader `terrain_splat` : transitions organiques entre matériaux (frontières déformées, tramées ou cernées) ; fin des cellules rectangulaires.
- Végétation multicouche en sprites pixel art (feuillus, pins, buissons, fougères, herbes hautes, fleurs, champignons), distribution par bruit (bosquets, clairières), ombres portées du soleil.
- Géométrie : maisons (toit épais, faîtière, porte encadrée, fenêtres à volets, cheminée), rochers anguleux, tonneaux, caisses, clôtures.
- Atmosphère réduite (brouillard, bloom, vignettage, particules) ; presets jour/crépuscule/nuit révisés ; flou de profondeur plus discret.
- Correction : les lanternes projetaient des ombres carrées (leur propre structure bloquait la lampe) ; ombres ponctuelles désactivées.

## 0.1.1
- Shader de vent pour touffes et fleurs (`foliage.gdshader`, billboard vertical, base fixe).
- Profondeur de champ renforcée (flou proche et lointain visibles, héros net), caméra plus haute (44°) et zoom 1,25.
- Palette d'herbe plus calme, saturation neutre, suppression des plaques de terre carrées. Captures mises à jour.

## 0.1.0 — Phase 1
- Nouveau départ : l'ancien prototype pygame est retiré (récupérable dans l'historique git, commit `29d8ba0`).
- Projet Godot 4.7 (Forward+) et addon `hd2d` : `HD2DRenderer`, `HD2DCamera`, `HD2DSprite`, `HD2DSpriteAnimator`, `HD2DTerrain`, `HD2DMaterials`, `HD2DProps`, profils (render, camera, lighting) avec JSON, 8 presets d'éclairage et cycle jour/nuit, panneau de debug, outil de capture.
- Shaders : eau pixel art, vignettage.
- Asset Factory : 15 textures procédurales (canaux albedo/normal/roughness/height/emission/metallic), meshes GLB (maisons, arbres, pins, rochers, cristaux, lanterne), sprites de végétation, manifeste, validation, CLI, 18 tests.
- Sandbox 30 × 30 : trois niveaux de hauteur, escalier, chemin pavé, 4 maisons, rochers, arbres, mare, cristaux émissifs, lanternes, brouillard volumétrique et localisé, particules, personnage contrôlable (clavier/manette).
