# Feuille de route

1. **Phase 1 — Proof of concept graphique** : fait (sandbox, rendu validé en captures). Reste à polir : voir `TODO.md`.
2. **Phase 2 — Abstraction** : extraire la sandbox en données, profils `.tres`, `HD2DMaterialProfile`, `HD2DBiomeProfile`, profils de qualité.
3. **Phase 3 — Asset Factory** : traitement de spritesheets (découpe, fond, ancrages, quantification, atlas, métadonnées), maillages supplémentaires (escaliers, ponts, murs, structures), textures manquantes (neige, glace, métal, industriel, extraterrestre), CLI `generate terrain`, `build --config`.
4. **Phase 4 — Génération procédurale** : biomes pilotés par données, terrains et placement déterministes, biomes de démonstration (forêt, désert, montagne enneigée, village, monde industriel, colonie futuriste, monde extraterrestre).
5. **Phase 5 — Plugin Godot** : scène HD-2D préconfigurée, profils, presets, validation des filtres et de la densité de texels.
6. **Phase 6 — Industrialisation** : tests Godot, benchmarks CPU/GPU, exemples, distribution.
