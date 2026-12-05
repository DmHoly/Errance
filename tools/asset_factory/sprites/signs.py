"""Enseignes néon pixel art : plaque sombre, tubes lumineux d'un pixel, pseudo-caractères composés de segments (lisibles comme des glyphes
sans reproduire de marque réelle). Les tubes sont les seuls pixels clairs : le shader neon_sign n'émet que ce qui dépasse un seuil de luminance.
Palette volontairement non conventionnelle : turquoise, sodium, vert acide, rouge sombre, blanc froid (pas de rose/bleu cliché)."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from ..core import ASSETS, register, rng

TUBES = {"turquoise": (70, 255, 226), "sodium": (255, 154, 40), "acid": (176, 255, 70), "red": (255, 70, 56), "white": (214, 236, 255)}
PLATE = (14, 16, 18, 255)
RIM = (38, 42, 46, 255)
# segments d'un caractère 5x9 : (x0, y0, x1, y1) en cellules locales (lignes horizontales / verticales)
SEGS = [(0, 0, 4, 0), (0, 4, 4, 4), (0, 8, 4, 8), (0, 0, 0, 4), (4, 0, 4, 4), (0, 4, 0, 8), (4, 4, 4, 8), (0, 0, 4, 4), (4, 0, 0, 4), (2, 0, 2, 8)]


def _line(img: np.ndarray, x0: int, y0: int, x1: int, y1: int, col) -> None:
    n = max(abs(x1 - x0), abs(y1 - y0), 1)
    for i in range(n + 1):
        x = round(x0 + (x1 - x0) * i / n)
        y = round(y0 + (y1 - y0) * i / n)
        if 0 <= y < img.shape[0] and 0 <= x < img.shape[1]:
            img[y, x] = (*col, 255)


def _plate(w: int, h: int) -> np.ndarray:
    img = np.zeros((h, w, 4), np.uint8)
    img[:, :] = PLATE
    img[0, :] = RIM
    img[-1, :] = RIM
    img[:, 0] = RIM
    img[:, -1] = RIM
    return img


def _glyph(img: np.ndarray, ox: int, oy: int, g: np.random.Generator, col) -> None:
    k = int(g.integers(2, 5))
    for s in g.choice(len(SEGS), size=k, replace=False):
        x0, y0, x1, y1 = SEGS[int(s)]
        _line(img, ox + x0, oy + y0, ox + x1, oy + y1, col)
    if g.random() < .35:
        _line(img, ox + 2, oy + 10, ox + 2, oy + 10, col)               # point diacritique


def horizontal(seed: int, tube: str, chars: int) -> np.ndarray:
    g = rng(seed, "sign_h", tube)
    w, h = 4 + chars * 8 + 2, 18
    img = _plate(w, h)
    col = TUBES[tube]
    for i in range(chars):
        _glyph(img, 4 + i * 8, 4, g, col)
    _line(img, 2, 2, w - 3, 2, col)                                    # filet supérieur
    return img


def vertical(seed: int, tube: str, chars: int) -> np.ndarray:
    g = rng(seed, "sign_v", tube)
    w, h = 12, 4 + chars * 13
    img = _plate(w, h)
    col = TUBES[tube]
    for i in range(chars):
        _glyph(img, 4, 3 + i * 13, g, col)
    for y in range(2, h - 2, 4):                                       # liseré vertical en pointillés
        _line(img, 1, y, 1, y + 1, col)
    return img


def icon(kind: str, tube: str) -> np.ndarray:
    col = TUBES[tube]
    img = _plate(20, 20)
    if kind == "chevron":
        for k in range(3):
            _line(img, 4, 4 + k * 4, 10, 10 + k * 4 - 2, col)
            _line(img, 16, 4 + k * 4, 10, 10 + k * 4 - 2, col)
    elif kind == "ring":
        for a in np.linspace(0, 6.283, 40):
            x, y = round(10 + 6.5 * np.cos(a)), round(10 + 6.5 * np.sin(a))
            img[y, x] = (*col, 255)
        _line(img, 10, 6, 10, 14, col)
    else:                                                               # croix médicale
        _line(img, 10, 4, 10, 16, col)
        _line(img, 4, 10, 16, 10, col)
    return img


def build_all(seed: int = 42) -> list[Path]:
    out = ASSETS / "sprites" / "signs"
    out.mkdir(parents=True, exist_ok=True)
    made: dict[str, np.ndarray] = {}
    tubes = list(TUBES)
    for i in range(8):
        made[f"neon_h_{i}"] = horizontal(seed + i, tubes[i % len(tubes)], 3 + i % 4)
    for i in range(5):
        made[f"neon_v_{i}"] = vertical(seed + 50 + i, tubes[(i + 1) % len(tubes)], 2 + i % 3)
    for i, kind in enumerate(("chevron", "ring", "cross")):
        made[f"neon_i_{i}"] = icon(kind, tubes[(i * 2) % len(tubes)])
    files = []
    for name, arr in made.items():
        p = out / f"{name}.png"
        Image.fromarray(arr, "RGBA").save(p)
        files.append(p)
    register("sprites", "signs", files, seed, {"count": len(files)})
    return files
