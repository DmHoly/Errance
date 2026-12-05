# ERRANCE

Un voyageur sans nom marche de panneau en panneau. Il meurt, on le rappelle, il repart.

Un roguelike d'action vu de dessus, dans l'esprit des Zelda de la Game Boy et de la Super Nintendo, avec un monde infini : quand on atteint le bord d'un panneau, le suivant naît de la graine du run. Tous les dix panneaux, un Gardien ferme le passage.

Le récit est dans [`docs/LORE.md`](docs/LORE.md).

![La forêt](docs/foret.png) ![Les ruines](docs/ruines.png)
![Le marais](docs/marais.png) ![Le Gardien](docs/gardien.png)

## Jouer

```sh
./play.sh
```

Python 3.10 ou plus. Les dépendances (pygame-ce) s'installent au premier lancement.

| | Clavier | Manette Xbox |
|---|---|---|
| Déplacement | flèches, WASD (ZQSD) | stick gauche, croix |
| Épée | J, Espace | X, B |
| Esquive | K, Maj | A, RB, gâchette droite |
| Magie | L, E | Y, LB |
| Pause | Échap, P | Menu |

La manette est détectée au lancement et en cours de jeu (branchement à chaud).

## Où on en est

Jalon 1 : le ressenti. Tout est en formes de couleur, pour régler le jeu avant de dessiner.

- [x] déplacement, épée à fenêtre d'activation, esquive avec invincibilité, recul
- [x] panneaux générés à la volée, déterministes (graine, x, y)
- [x] ennemis qui annoncent leur coup, Gardien tous les 10 panneaux
- [x] arènes : un panneau sur quatre est scellé jusqu'à la victoire, avec un coffre à la clé
- [x] mort, retour au Foyer, compteur de morts
- [x] télégraphe des ennemis (point d'exclamation, trajectoire de la charge qui se verrouille)
- [x] soin : cœurs laissés par les ennemis (au moins un tous les 4), parfois posés dans un panneau, deux après un Gardien
- [x] magie : un trait de feu (L, E ou Y / LB), 2 charges qui se régénèrent et se rechargent en tuant
- [x] coffres à reliques (lame, bottes, cœur de pierre, sablier, fiole), un après chaque Gardien
- [x] arbre de Souvenirs au Foyer : chaque mort rapporte des fragments (1 par panneau, 3 ou plus par ennemi, 35 par Gardien) : se battre rapporte plus que fuir à dépenser en bonus permanents
- [x] personnages en vraies feuilles de sprites pixel art 32×32 : héros, esprit, gélatine, squelette, chauve-souris, Gardien. Générées avec FLUX.2 klein 4B + LoRA de feuilles de marche (`tools/spritelab/klein_sheet.py`, `slice_sheet.py`) : 4 directions, 3 images de marche chacune, bras levés (sort), saut (esquive), couché (mort)
- [x] props debout dessinés par le code (`tools/spritelab/props.py`) : arbres, pins, arbres morts, rochers, buissons, colonnes, torches animées, selon le biome, triés en profondeur avec ombres portées
- [x] sols en pixel art générés (`tools/spritelab/textures.py`, SDXL + répétition sans couture), chemin pavé, ceinture d'arbres ou de ruines autour de chaque panneau
- [x] rendu HD-2D (`errance/fx.py`) : flou de profondeur, lumière de la lanterne, halo, rayons, particules, vignette (`ERRANCE_FX=0` pour couper)
- [ ] décor (tuiles) en pixel art, puis rendu HD-2D (lumière, flou de profondeur)
- [x] musique générée (ACE-Step) : la marche, le Foyer, les Gardiens (M coupe le son) : `tools/musiclab/gen_music.py`

## Tests

```sh
.venv/bin/python -m pytest
```
La simulation (`errance/sim.py`) ne dépend pas de pygame : on la teste, et on pourra la faire jouer par des bots.

## Crédits

- Feuilles de sprites : [FLUX.2 klein base 4B](https://huggingface.co/black-forest-labs/FLUX.2-klein-base-4B) (Apache-2.0) avec le LoRA [svntax-dev/pixel_spritesheet_4walk_small_lora_v1](https://huggingface.co/svntax-dev/pixel_spritesheet_4walk_small_lora_v1) (Apache-2.0).
