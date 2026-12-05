# À faire

Constaté sur les captures, non résolu :
- Terrain trop « en blocs » : falaises de terre en bandes continues, bords de mare anguleux. Adoucir (biseaux, coins arrondis) tout en gardant la lisibilité.
- Ciel uni derrière le bord de la carte : cadrer pour masquer le bord du diorama ou ajouter un décor lointain.
- Végétation : le vent n'agite que les touffes (`foliage.gdshader`), pas les canopées. Canopées facettées avec triplanaire : bruyantes, à remplacer par des cartes de feuilles ou un mappage UV propre.
- Sprite du héros : 23 px de haut, provisoire (LoRA). Pas d'attaque, pas de saut. Remplaçable via `tools/asset_factory/sprites/`.
- Ombre du sprite : proxy circulaire seulement.
- SDFGI / éclairage indirect non activé (instabilité à évaluer).
- Import des textures : décodage direct des PNG ; export du jeu à valider (voir `RENDERING.md`).
- Performances : un seul profil de qualité, une seule machine, pas de mesure CPU.
- Absents : hologrammes, dissolution, distorsion thermique, matériaux émissifs animés, `HD2DMaterialProfile`, `HD2DBiomeProfile`, import/export JSON testé côté Godot, tests Godot automatisés.
- Dossier `assets/audio/` et `docs/LORE.md` conservés de l'ancien prototype ; pas encore reliés.

## Direction artistique (après la passe 0.2.0)
- Falaises/terrasses : le soubassement en pierre ressemble à un mur de soutènement ; ajouter dévers herbeux, mousse, éboulis.
- Rochers : enveloppes convexes mieux, mais encore un peu « blocs » ; ajouter mousse et variations de teinte.
- Arbres : 4 silhouettes de feuillus et 3 pins, formes encore répétitives ; ajouter troncs tordus, souches, branches, arbres morts.
- Ciel et arrière-plan lointain : le ciel est un dégradé uni ; ajouter montagnes/collines lointaines et nuages en couches.
- Eau : la mare du premier plan n'est pas visible depuis le cadrage de départ ; la recomposer.
- Héros : toujours 23 px, provisoire ; l'échelle de la scène est calée dessus.
- Crépuscule : encore sombre ; chercher plus de contraste chaud/froid.
- Pas de rendu de comparaison automatisé (les comparaisons sont visuelles, sur captures réelles).


## Après l'itération « forêt »

- Rayons de lumière : visibles surtout comme voile ; ajouter des cartes de rayons localisées (quads additifs) pour des faisceaux nets.
- Rochers : encore des enveloppes convexes anguleuses ; modeler des blocs avec strates.
- Feuillage : trois couches suffisent de loin, mais les pixels de premier plan sont gros (sprites proches de la caméra) ; prévoir une version à 2x de résolution.
- Quand un tronc se place pile sur l'axe caméra-héros, sa partie haute se dissout avec une coupe plate visible.
- Le sol du sentier est uniforme : ajouter racines traversantes et flaques.
- Sous-bois : fougères en forme de touffes raides, à redessiner.
- Héros provisoire (23 px) ; aucune animation de marche dédiée au shader de sprite.


## Biome cyberpunk (0.6.0)
- Contraste du chemin et densité visuelle sous les seuils de nuit (voir docs/VALIDATION.md) : la rue est trop sombre et uniforme ; pistes : pools de lumière sur chaussée, enseignes en nombre, textures de sol plus contrastées.
- Cohérence des masses (indice de Moran des hauteurs) sous le seuil : revoir la génération des hauteurs par quartier (une tentative de basse fréquence l'a dégradée).
- Vapeur : sprites trop carrés (particules sans texture) ; remplacer par un sprite pixel art.
- Façades : sens de lecture oblique depuis la caméra, ajouter des détails de relief (conduits, climatiseurs, escaliers de secours) sans augmenter la densité de géométrie.
- Végétation procédurale transposée en accumulation de déchets : seulement ébauchée (amas de mobilier).
