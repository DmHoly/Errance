"""Petits sprites de végétation (touffes, fleurs) en pixel art, avec alpha : instanciés en masse via MultiMesh côté moteur."""
from __future__ import annotations

import numpy as np
from PIL import Image

from ..core import ASSETS, hex_color, register, rng


def _px(img: np.ndarray, x: int, y: int, c: str) -> None:
    if 0 <= x < img.shape[1] and 0 <= y < img.shape[0]:
        img[y, x] = (*hex_color(c), 255)


def tufts(seed: int) -> list:
    """Planche 4 x 1 de 16x16 : trois touffes d'herbe et une fleur."""
    g = rng(seed, "tufts")
    sheet = np.zeros((16, 64, 4), np.uint8)
    cols = ["#2c6a36", "#3d8a3e", "#58a548", "#7cc060", "#a3d97a"]
    for k in range(3):
        for _ in range(5 + k * 2):
            x = int(g.integers(3, 13)) + k * 16
            hgt = int(g.integers(4, 9 + k))
            lean = int(g.integers(-1, 2))
            for j in range(hgt):
                _px(sheet, x + (lean if j > hgt // 2 else 0), 15 - j, cols[min(4, 1 + j * 4 // hgt)])
    for dx, col in ((0, "#fbf3dc"),):
        x0 = 48
        for j in range(6):
            _px(sheet, x0 + 8, 15 - j, "#3d8a3e")
        _px(sheet, x0 + 7, 8, "#3d8a3e")
        for ox, oy in ((0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)):
            _px(sheet, x0 + 8 + ox, 7 + oy, col)
        _px(sheet, x0 + 8, 7, "#f6c84c")
    out = ASSETS / "sprites" / "tufts.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(sheet).save(out)
    register("sprite", "tufts", [out], seed, {"cell": 16, "count": 4})
    return [out]
