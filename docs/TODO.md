# À faire (phase 1 → 2)

Constaté sur les captures, non résolu :
- Terrain trop « en blocs » : falaises de terre en bandes continues, bords de mare anguleux. Adoucir (biseaux, coins arrondis) tout en gardant la lisibilité.
- Profondeur de champ à peine perceptible : régler la distance de mise au point et la transition.
- Ciel uni derrière le bord de la carte : cadrer pour masquer le bord du diorama ou ajouter un décor lointain.
- Végétation : touffes en billboard sans vent ; shader de vent à écrire (`foliage.gdshader`). Canopées facettées avec triplanaire : bruyantes, à remplacer par des cartes de feuilles ou un mappage UV propre.
- Sprite du héros : 23 px de haut, provisoire (LoRA). Pas d'attaque, pas de saut. Remplaçable via `tools/asset_factory/sprites/`.
- Ombre du sprite : proxy circulaire seulement.
- SDFGI / éclairage indirect non activé (instabilité à évaluer).
- Import des textures : décodage direct des PNG ; export du jeu à valider (voir `RENDERING.md`).
- Performances : un seul profil de qualité, une seule machine, pas de mesure CPU.
- Absents : hologrammes, dissolution, distorsion thermique, matériaux émissifs animés, `HD2DMaterialProfile`, `HD2DBiomeProfile`, import/export JSON testé côté Godot, tests Godot automatisés.
- Dossier `assets/audio/` et `docs/LORE.md` conservés de l'ancien prototype ; pas encore reliés.
