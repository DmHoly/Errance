"""Adoucit les contours noirs d'un sprite : chaque pixel de bord très sombre prend la teinte des pixels intérieurs voisins, assombrie.
Le contour reste lisible sans détacher le personnage du décor en noir pur (contour « sélectif »)."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image


def soften_outline(src: Path, dst: Path, cell: int = 32, luminance_max: float = 60.0, darken: float = 0.58) -> int:
    img = np.array(Image.open(src).convert("RGBA"))
    out = img.copy()
    h, w = img.shape[:2]
    changed = 0
    for cy in range(0, h, cell):
        for cx in range(0, w, cell):
            tile = img[cy:cy + cell, cx:cx + cell]
            alpha = tile[..., 3] > 0
            pad = np.pad(alpha, 1)
            edge = alpha & ~(pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:])
            lum = tile[..., :3] @ np.array([.299, .587, .114])
            for y, x in np.argwhere(edge & (lum < luminance_max)):
                neigh = []
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        yy, xx = y + dy, x + dx
                        if 0 <= yy < cell and 0 <= xx < cell and alpha[yy, xx] and not edge[yy, xx]:
                            neigh.append(tile[yy, xx, :3])
                if neigh:
                    col = np.mean(neigh, axis=0) * darken
                    out[cy + y, cx + x, :3] = np.clip(col, 0, 255).astype(np.uint8)
                    changed += 1
    Image.fromarray(out).save(dst)
    return changed


def recolor(src: Path, dst: Path, hue_from: tuple[float, float], hue_to: float, sat_mul: float = 1.0, val_mul: float = 1.0) -> int:
    """Remplace les teintes comprises dans hue_from (degrés) par hue_to en gardant saturation/valeur relatives (ex. cape turquoise -> rouge)."""
    img = Image.open(src).convert("RGBA")
    hsv = np.array(img.convert("RGB").convert("HSV")).astype(float)
    alpha = np.array(img)[..., 3]
    hue = hsv[..., 0] * 360 / 255
    lo, hi = hue_from
    mid = (lo + hi) / 2
    m = (hue >= lo) & (hue <= hi) & (alpha > 0)
    hsv[..., 0] = np.where(m, (hue_to + (hue - mid)) * 255 / 360 % 255, hsv[..., 0])
    hsv[..., 1] = np.where(m, np.clip(hsv[..., 1] * sat_mul, 0, 255), hsv[..., 1])
    hsv[..., 2] = np.where(m, np.clip(hsv[..., 2] * val_mul, 0, 255), hsv[..., 2])
    out = Image.fromarray(hsv.astype(np.uint8), "HSV").convert("RGB").convert("RGBA")
    out.putalpha(Image.fromarray(alpha))
    out.save(dst)
    return int(m.sum())
