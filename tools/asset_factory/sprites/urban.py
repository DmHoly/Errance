"""Sprites urbains pixel art : affiches murales et feuille de vapeur. Déterministes (graine), palettes limitées, alpha quantifié
(la vapeur reste du pixel art : 4 niveaux d'opacité, bords tramés, pas de dégradé lisse)."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from ..core import ASSETS, register, rng

POSTER_PAL = [
    ((196, 170, 120), (60, 46, 36), (214, 90, 40)),      # papier jaune, encre brune, sodium
    ((70, 80, 84), (18, 22, 24), (80, 220, 200)),         # gris acier, noir, turquoise
    ((150, 60, 52), (24, 18, 18), (232, 224, 200)),       # rouge sombre, noir, crème
    ((120, 130, 96), (28, 34, 26), (190, 240, 90)),       # vert terne, noir, vert acide
    ((200, 196, 184), (40, 40, 44), (220, 60, 50)),       # blanc cassé, gris, rouge
]


def poster(seed: int, idx: int) -> np.ndarray:
    """Affiche 16x24 : fond de papier, forme géométrique (cercle, diagonales, barres), lignes de « texte », usure et déchirures."""
    g = rng(seed, "poster", str(idx))
    paper, ink, accent = POSTER_PAL[idx % len(POSTER_PAL)]
    w, h = 16, 24
    img = np.zeros((h, w, 4), np.uint8)
    img[:, :] = (*paper, 255)
    kind = int(g.integers(0, 3))
    yy, xx = np.mgrid[0:h, 0:w]
    if kind == 0:                                           # disque
        m = (xx - 8) ** 2 + (yy - 9) ** 2 < 25
        img[m] = (*accent, 255)
    elif kind == 1:                                         # diagonales
        m = ((xx + yy) % 6 < 2) & (yy < 15)
        img[m] = (*accent, 255)
    else:                                                   # barres verticales
        for x in range(2, 14, 3):
            img[2: int(g.integers(8, 16)), x: x + 2] = (*accent, 255)
    for row in range(16, 22, 2):                            # « texte » : segments
        x = 2
        while x < 14:
            ln = int(g.integers(2, 6))
            img[row, x: min(x + ln, 14)] = (*ink, 255)
            x += ln + 1
    img[0, :] = (*ink, 255)
    img[:, 0] = (*ink, 255)
    img[:, -1] = (*ink, 255)
    for _ in range(int(g.integers(8, 20))):                 # usure : pixels arrachés / salis
        x, y = int(g.integers(w)), int(g.integers(h))
        img[y, x] = (*[int(c * 0.55) for c in paper], 255)
    for _ in range(int(g.integers(1, 4))):                  # déchirures sur les bords : pixels transparents
        x, y = int(g.integers(w)), int(g.integers(h))
        if g.random() < .5:
            x = 0 if g.random() < .5 else w - 1
        else:
            y = 0 if g.random() < .5 else h - 1
        img[y, x, 3] = 0
    return img


def steam_frame(seed: int, idx: int, size: int = 32) -> np.ndarray:
    """Bouffée de vapeur : champ de métaballes, opacité quantifiée à 4 niveaux avec bords tramés (Bayer), blanc légèrement chaud."""
    g = rng(seed, "steam", str(idx))
    yy, xx = np.mgrid[0:size, 0:size] + .5
    f = np.zeros((size, size))
    for _ in range(int(g.integers(5, 9))):
        cx, cy = g.normal(size / 2, size * .12), g.normal(size * .55, size * .14)
        r = float(g.uniform(size * .1, size * .22))
        f += np.clip(1 - ((xx - cx) ** 2 + (yy - cy) ** 2) / (r * r), 0, 1)
    f = np.clip(f * .8, 0, 1)
    bayer = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0
    thr = np.tile(bayer, (size // 4, size // 4))
    levels = np.floor(f * 4 + (thr - .5) * .9).clip(0, 3)
    alpha = (np.array([0, 60, 110, 170])[levels.astype(int)]).astype(np.uint8)
    img = np.zeros((size, size, 4), np.uint8)
    img[..., 0] = 226
    img[..., 1] = 222
    img[..., 2] = 214
    img[..., 3] = alpha
    return img


def build_all(seed: int = 42) -> list[Path]:
    out = ASSETS / "sprites" / "urban"
    out.mkdir(parents=True, exist_ok=True)
    files = []
    for i in range(8):
        p = out / f"poster_{i}.png"
        Image.fromarray(poster(seed, i), "RGBA").save(p)
        files.append(p)
    sheet = np.concatenate([steam_frame(seed, i) for i in range(4)], axis=1)       # 4 images côte à côte (128x32)
    p = out / "steam_sheet.png"
    Image.fromarray(sheet, "RGBA").save(p)
    files.append(p)
    register("sprites", "urban", files, seed, {"count": len(files)})
    return files
