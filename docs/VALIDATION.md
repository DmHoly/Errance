# Validation automatique de la composition (biome cyberpunk)

Graines de référence : 7, 21, 42 · 5 scènes par graine (entrée, rue, place, ruelle, fond) · rendu réel 1080p.
Les mêmes graines servent à toutes les itérations : `python tools/validate_city.py`. Seuils : `HD2DCompositionValidator.THRESHOLDS`.

| critère | sans directeur | avec directeur | seuil | verdict | vs référence |
|---|---|---|---|---|---|
| hero_visibility | 0.433 (échec) | **1.000** | ≥ 0.9 | ok |  |
| path_visible | 0.538 (échec) | **1.000** | ≥ 0.8 | ok |  |
| path_contrast | 0.020 (échec) | **0.024** | ≥ 0.035 | échec |  |
| density | 0.022 (échec) | **0.023** | ≥ 0.03 ≤ 0.16 | échec |  |
| busy_blocks | 0.132 (ok) | **0.099** | ≤ 0.45 | ok |  |
| local_contrast | 0.079 (ok) | **0.066** | ≥ 0.045 | ok |  |
| palette_coherence | 0.972 (ok) | **0.980** | ≥ 0.6 | ok |  |
| overexposed | 0.008 (ok) | **0.001** | ≤ 0.04 | ok |  |
| flicker | 0.050 (ok) | **0.104** | ≤ 0.5 | ok |  |
| gpu_ms | 2.044 (ok) | **2.055** | ≤ 8.0 | ok |  |
| occlusion_rate | 0.395 (échec) | **0.006** | ≤ 0.05 | ok |  |
| mass_coherence | -0.097 (échec) | **0.094** | ≥ 0.15 | échec |  |
| clark_evans | 1.551 (info) | **1.724** |  | info |  |
| open_ratio | 0.439 (ok) | **0.519** | ≥ 0.12 ≤ 0.55 | ok |  |

## Par scène (avec directeur, moyenne des graines)

| scène | héros visible | chemin vu | contraste chemin | densité | contraste local | palette | flicker | GPU ms |
|---|---|---|---|---|---|---|---|---|
| entree | 1.000 | 1.000 | 0.040 | 0.031 | 0.096 | 0.938 | 0.077 | 2.077 |
| rue | 1.000 | 1.000 | 0.013 | 0.021 | 0.069 | 0.983 | 0.126 | 2.133 |
| place | 1.000 | 1.000 | 0.013 | 0.017 | 0.048 | 0.990 | 0.145 | 2.000 |
| ruelle | 1.000 | 1.000 | 0.019 | 0.025 | 0.074 | 0.989 | 0.108 | 2.052 |
| fond | 1.000 | 1.000 | 0.032 | 0.022 | 0.042 | 0.999 | 0.065 | 2.012 |

Captures : `captures/val/seed<N>_<dir|nodir>_<scène>.png`.
