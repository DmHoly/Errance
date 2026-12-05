# Changelog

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
