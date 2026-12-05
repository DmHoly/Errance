"""Feuillage pixel art multicouche, sans contour noir : amas de « touffes » de feuilles éclairées par une sphère, ordonnés en trois couches
(fond sombre, milieu, avant clair et clairsemé). Le moteur superpose les trois couches avec un léger décalage en profondeur sur chaque
extrémité de branche. Les bords sont irréguliers (feuilles individuelles), la teinte des bords du bas est assombrie (ombre propre) au lieu
d'un trait noir. Palettes cohérentes par famille."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from ..core import ASSETS, register, rng
from .vegetation import _bayer_at, ramp

PALETTES = {
    "oak": ramp("#10261a", "#1a3b24", "#27522c", "#386c34", "#528a40", "#78a850", "#a4c868"),
    "beech": ramp("#1c2c18", "#2c421c", "#42602a", "#5c7e34", "#7e9c44", "#a4b856", "#cad070"),
    "autumn": ramp("#2c1418", "#4c1e1c", "#74301c", "#9c4a20", "#c06a28", "#dc8c3a", "#f0b858"),
    "conifer": ramp("#0a1c1a", "#102e28", "#184234", "#235a40", "#34744c", "#4c8e5a", "#72ac70"),
    "light": ramp("#24361c", "#37502a", "#4f6c36", "#6c8a44", "#8ca856", "#b0c670", "#d2e090"),
    "fern": ramp("#142a1a", "#1e4224", "#2c5c2e", "#3e7a38", "#58963f", "#7ab254", "#a0cc6c"),
}
LIGHT = np.array([-.5, -.75, .45])
LIGHT /= np.linalg.norm(LIGHT)


def _field(g, w: int, h: int, n_puffs: int, spread: tuple[float, float], base_r: tuple[float, float]) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w] + .5
    f = np.zeros((h, w))
    for _ in range(n_puffs):
        cx = w / 2 + g.normal(0, w * spread[0])
        cy = h / 2 + g.normal(0, h * spread[1])
        r = g.uniform(*base_r) * min(w, h)
        d2 = ((xx - cx) ** 2 + ((yy - cy) * 1.15) ** 2) / (r * r)
        f = np.maximum(f, np.clip(1 - d2, 0, 1) ** .6)
    return f


def leaf_cluster(seed: int, family: str, layer: int, w: int = 96, h: int = 78) -> np.ndarray:
    """layer 0 : fond sombre dense ; 1 : milieu ; 2 : avant clair clairsemé (la lumière passe)."""
    g = rng(seed, "cluster", family, str(layer))
    pal = PALETTES[family]
    f = _field(g, w, h, int(w * h / 600) + int(g.integers(0, 3)), (.2, .16), (.18, .3))
    gy, gx = np.gradient(f)
    nrm = np.stack([-gx * 4, -gy * 4, np.clip(f, 0, 1) + .3], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True) + 1e-9
    lam = np.clip((nrm * LIGHT).sum(-1), -1, 1)
    cv = np.zeros((h, w, 4), np.uint8)
    thr = {0: .18, 1: .3, 2: .42}[layer]
    keep = {0: .97, 1: .9, 2: .66}[layer]
    shift = {0: -1.3, 1: 0.0, 2: 1.1}[layer]
    order = [(y, x) for y in range(0, h, 2) for x in range(0, w, 2)]
    g.shuffle(order)
    for y, x in order:
        yy, xx = min(h - 1, y + 1), min(w - 1, x + 1)
        if f[yy, xx] < thr + g.uniform(-.08, .08) or g.random() > keep:
            continue
        # chaque touffe : 2 à 3 pixels de large, teinte selon l'éclairage local, l'altitude (ombre propre en bas) et un aléa par touffe
        under = (y / h - .5) * .9
        t = 3.2 + lam[yy, xx] * 2.2 + shift - max(0.0, under) * 1.8 + g.normal(0, .55) + (f[yy, xx] - .5) * 1.2
        idx = int(np.clip(np.floor(t + (_bayer_at(h, w)[yy, xx] - .5) * .5 + .5), 0, len(pal) - 1))
        dw, dh = int(g.integers(2, 4)), int(g.integers(2, 3))
        cv[y:y + dh, x:x + dw, :3] = pal[idx]
        cv[y:y + dh, x:x + dw, 3] = 255
        if g.random() < .18 and idx >= 3:                                # brillance de feuille
            cv[y, x, :3] = pal[min(len(pal) - 1, idx + 1)]
    # trouées : retire quelques groupes de pixels pour que le ciel / les branches se lisent entre les amas
    holes = int({0: 2, 1: 5, 2: 9}[layer] * w * h / 3300) + 1
    for _ in range(holes):
        cx, cy, r = int(g.integers(4, w - 4)), int(g.integers(4, h - 4)), int(g.integers(2, 5))
        yy2, xx2 = np.mgrid[0:h, 0:w]
        cv[((xx2 - cx) ** 2 + (yy2 - cy) ** 2) < r * r, 3] = 0
    return cv


def conifer_frond(seed: int, layer: int, w: int = 72, h: int = 52) -> np.ndarray:
    """Étage de branche de conifère : masse large et plate de touffes d'aiguilles, bord inférieur en pointes retombantes."""
    g = rng(seed, "frond", str(layer))
    pal = PALETTES["conifer"]
    cv = np.zeros((h, w, 4), np.uint8)
    yy, xx = np.mgrid[0:h, 0:w] + .5
    f = np.zeros((h, w))
    for _ in range(int(g.integers(5, 8))):
        cx, cy = w / 2 + g.normal(0, w * .2), h * .42 + g.normal(0, h * .07)
        rx, ry = g.uniform(.16, .26) * w, g.uniform(.2, .3) * h
        f = np.maximum(f, np.clip(1 - ((xx - cx) / rx) ** 2 - ((yy - cy) / ry) ** 2, 0, 1) ** .6)
    gy, gx = np.gradient(f)
    nrm = np.stack([-gx * 4, -gy * 4, f + .3], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True) + 1e-9
    lam = np.clip((nrm * LIGHT).sum(-1), -1, 1)
    shift = {0: -1.2, 1: 0.0, 2: 1.0}[layer]
    keep = {0: .97, 1: .9, 2: .7}[layer]
    for y in range(0, h - 2, 2):
        for x in range(0, w - 2, 2):
            if f[y + 1, x + 1] < .22 or g.random() > keep:
                continue
            t = 3.1 + lam[y + 1, x + 1] * 2.0 + shift - max(0.0, (y / h - .35)) * 2.4 + g.normal(0, .5)
            idx = int(np.clip(np.floor(t + (_bayer_at(h, w)[y, x] - .5) * .5 + .5), 0, len(pal) - 1))
            cv[y:y + 3, x:x + 2, :3] = pal[idx]
            cv[y:y + 3, x:x + 2, 3] = 255
    for x in range(1, w - 1):                                              # pointes retombantes
        col = np.nonzero(cv[:, x, 3])[0]
        if len(col) and g.random() < .55:
            yb = int(col.max())
            for j in range(1, int(g.integers(2, 7))):
                if yb + j < h:
                    cv[yb + j, x, :3] = pal[max(0, int(np.clip(2 + shift, 0, 6)))]
                    cv[yb + j, x, 3] = 255
    return cv


def fern_big(seed: int, w: int = 64, h: int = 40) -> np.ndarray:
    """Fougère à frondes arquées, folioles en paires, pointes claires ; sans contour."""
    g = rng(seed, "fernbig")
    pal = PALETTES["fern"]
    cv = np.zeros((h, w, 4), np.uint8)
    cx, base = w / 2, h - 1
    n = int(g.integers(6, 9))
    for i in range(n):
        side = (i - (n - 1) / 2) / ((n - 1) / 2)
        L = g.uniform(24, 34) * (1 - .22 * abs(side))
        ang0 = np.pi / 2 - side * 1.3 + g.normal(0, .1)
        prev = np.array([cx, base])
        for s in range(int(L * 1.6)):
            u = s / (L * 1.6)
            ang = ang0 + side * u * u * 2.6                            # retombe en bout de fronde
            p = prev + np.array([np.cos(ang), -np.sin(ang)]) * .9
            x, y = int(round(p[0])), int(round(p[1]))
            if 0 <= x < w and 0 <= y < h:
                cv[y, x, :3] = pal[2]
                cv[y, x, 3] = 255
                if s % 2 == 0 and 0.12 < u < .97:
                    ll = (1 - u) * 6 + 1.5
                    for k in (-1, 1):
                        for j in range(1, int(ll)):
                            lx = int(round(p[0] + k * j * .95))
                            ly = int(round(p[1] + j * .45 - 0 * k))
                            if 0 <= lx < w and 0 <= ly < h and cv[ly, lx, 3] == 0:
                                tone = 3 + (j < ll * .5) + (k < 0) + (u > .6)
                                cv[ly, lx, :3] = pal[min(len(pal) - 1, int(tone))]
                                cv[ly, lx, 3] = 255
            prev = p
    return cv


def shrub(seed: int, family: str = "oak", w: int = 68, h: int = 46, berries: bool = False) -> np.ndarray:
    """Buisson dense : amas de feuilles aplati à la base, qui se fond dans le sol (base assombrie, pas de trait noir)."""
    cv = leaf_cluster(seed, family, 1, w, h)
    g = rng(seed, "shrub")
    cv2 = leaf_cluster(seed + 1, family, 2, w, h)
    m = cv2[..., 3] > 0
    cv[m] = cv2[m]
    cv[int(h * .8):, :, 3] = 0                                            # base plate, posée au sol
    if berries:
        ys, xs = np.nonzero(cv[..., 3])
        for _ in range(8):
            i = int(g.integers(len(ys)))
            cv[ys[i], xs[i], :3] = (206, 60, 70)
            cv[ys[i], min(w - 1, xs[i] + 1), :3] = (240, 130, 130)
    return cv


def build_all(seed: int = 42) -> list[Path]:
    out_dir = ASSETS / "sprites" / "foliage"
    out_dir.mkdir(parents=True, exist_ok=True)
    made: dict[str, np.ndarray] = {}
    for fam in ("oak", "beech", "autumn", "light"):
        for variant in range(3):
            for layer in range(3):
                made[f"{fam}_{variant}_l{layer}"] = leaf_cluster(seed + variant * 7, fam, layer)
    for variant in range(3):
        for layer in range(3):
            made[f"conifer_{variant}_l{layer}"] = conifer_frond(seed + variant * 5, layer)
    for i in range(4):
        made[f"fern_{i}"] = fern_big(seed + 100 + i)
    for i in range(3):
        made[f"shrub_{i}"] = shrub(seed + 200 + i, "oak" if i < 2 else "beech")
    made["shrub_berry_0"] = shrub(seed + 210, "oak", berries=True)
    made["shrub_dark_0"] = shrub(seed + 220, "conifer")
    files = []
    for name, cv in made.items():
        p = out_dir / f"{name}.png"
        Image.fromarray(cv, "RGBA").save(p)
        files.append(p)
    register("sprites", "foliage", files, seed, {"count": len(files)})
    return files
