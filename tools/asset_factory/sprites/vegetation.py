"""Végétation en sprites pixel art (arbres, pins, buissons, fougères, herbes hautes, fleurs) : volumes éclairés par le haut-gauche,
quantifiés sur une rampe courte, bords tramés, contour sombre sélectif. Chaque sprite est posé pieds en bas, centré horizontalement."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from ..core import ASSETS, hex_color, ramp, register, rng
from ..textures.generators import _BAYER4

LEAF_G = ramp("#17301f", "#21452a", "#2e5e32", "#417a3a", "#5c9748", "#86b862")
LEAF_Y = ramp("#2a3a1a", "#3e5222", "#566c2a", "#74883a", "#98a64a", "#c0c468")
LEAF_A = ramp("#3c1a1c", "#62261e", "#8c3a20", "#b45a26", "#d68432", "#eeb44e")
PINE_G = ramp("#10241e", "#183a2c", "#235239", "#326c46", "#4a8a58", "#72aa6c")
BARK2 = ramp("#1e1412", "#32221c", "#4a342a", "#664a38", "#86664c")
LIGHT = np.array([-0.55, -0.7, 0.55])
LIGHT = LIGHT / np.linalg.norm(LIGHT)


def _bayer_at(h: int, w: int) -> np.ndarray:
    return np.tile(_BAYER4, (h // 4 + 1, w // 4 + 1))[:h, :w]


def _noise2(g: np.random.Generator, h: int, w: int, cell: int) -> np.ndarray:
    lat = g.random((h // cell + 2, w // cell + 2))
    ys, xs = np.mgrid[0:h, 0:w] / cell
    y0, x0 = ys.astype(int), xs.astype(int)
    fy, fx = ys - y0, xs - x0
    a = lat[y0, x0] * (1 - fx) + lat[y0, x0 + 1] * fx
    b = lat[y0 + 1, x0] * (1 - fx) + lat[y0 + 1, x0 + 1] * fx
    return a * (1 - fy) + b * fy


def _shade_spheres(g, canvas: np.ndarray, circles, pal: np.ndarray, rough: float = .13, leaf_cell: int = 3) -> None:
    """Dessine l'union de sphères éclairées : indice de rampe = éclairement, tramé aux transitions, contour sombre sélectif."""
    h, w = canvas.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w] + .5
    zbuf = np.full((h, w), -1e9)
    ident = np.full((h, w), -1)
    nrm = np.zeros((h, w, 3))
    cover = np.full((h, w), -1e9)
    noise = _noise2(g, h, w, 2)
    for i, (cx, cy, r, zc) in enumerate(circles):
        dx, dy = xx - cx, yy - cy
        d2 = dx * dx + dy * dy
        inside = d2 < r * r * (1 + rough * (noise - .5) * 2)
        z = np.sqrt(np.clip(r * r - d2, 0, None)) + zc
        m = inside & (z > zbuf)
        zbuf = np.where(m, z, zbuf)
        ident = np.where(m, i, ident)
        n = np.stack([dx / r, dy / r, np.sqrt(np.clip(1 - d2 / (r * r), 0, 1))], -1)
        nrm = np.where(m[..., None], n, nrm)
    mask = ident >= 0
    lam = np.clip((nrm * LIGHT).sum(-1), -1, 1)
    leaf = _noise2(g, h, w, leaf_cell) - .5
    t = np.clip(.5 + lam * .66 + leaf * .34, 0, 1) * (len(pal) - 1.2)
    idx = np.clip(np.floor(t + (_bayer_at(h, w) - .5) * .45 + .5), 1, len(pal) - 1).astype(int)
    rgb = pal[idx]
    # contour : pixel du bord extérieur, et lignes d'occlusion entre amas différents
    pad = np.pad(ident, 1, constant_values=-1)
    edge = np.zeros((h, w), bool)
    under = np.zeros((h, w), bool)
    for oy, ox in ((0, 1), (2, 1), (1, 0), (1, 2)):
        nb = pad[oy:oy + h, ox:ox + w]
        edge |= mask & (nb < 0)
        zn = np.pad(zbuf, 1, constant_values=-1e9)[oy:oy + h, ox:ox + w]
        under |= mask & (nb >= 0) & (nb != ident) & (zn > zbuf + 1.5)
    rgb = np.where((edge | under)[..., None], pal[0], rgb)
    canvas[mask, :3] = rgb[mask]
    canvas[mask, 3] = 255


def _trunk(canvas: np.ndarray, cx: float, y_top: int, y_bot: int, w_top: float, w_bot: float, g) -> None:
    h, w = canvas.shape[:2]
    for y in range(y_top, y_bot):
        t = (y - y_top) / max(1, y_bot - y_top - 1)
        half = (w_top + (w_bot - w_top) * t ** 2.2) / 2
        sway = np.sin(y * .35) * .4
        for x in range(int(cx - half - 1 + sway), int(cx + half + 2 + sway)):
            if 0 <= x < w and abs(x - cx - sway) <= half:
                u = (x - (cx + sway - half)) / (2 * half)
                tone = 3 if u < .28 else (2 if u < .62 else 1)
                if (y + x * 2) % 7 == 0:
                    tone -= 1
                canvas[y, x, :3] = BARK2[max(1, tone)]
                canvas[y, x, 3] = 255
        for x in (int(round(cx - half + sway)) - 1, int(round(cx + half + sway)) + 1):
            if 0 <= x < w:
                canvas[y, x, :3] = BARK2[0]
                canvas[y, x, 3] = 255
    for x in range(int(cx - w_bot / 2 - 1), int(cx + w_bot / 2 + 2)):        # empattement
        if 0 <= x < w:
            canvas[y_bot - 1, x, :3] = BARK2[0]
            canvas[y_bot - 1, x, 3] = 255


def tree(seed: int, kind: str = "green", w: int = 72, h: int = 88) -> np.ndarray:
    g = rng(seed, "veg_tree", kind)
    pal = {"green": LEAF_G, "yellow": LEAF_Y, "autumn": LEAF_A}[kind]
    cv = np.zeros((h, w, 4), np.uint8)
    cx = w / 2
    top = 6
    _trunk(cv, cx + g.uniform(-1, 1), int(h * .5), h - 1, 6, 10, g)
    circles = []
    base_y = h * .40
    n = int(g.integers(9, 12))
    for i in range(n):
        a = g.uniform(0, 2 * np.pi)
        rr = g.uniform(0, 1) ** .7
        px = cx + np.cos(a) * rr * 19
        py = base_y + np.sin(a) * rr * 14 - 3
        r = g.uniform(11, 16) * (1.0 - .22 * rr)
        circles.append((px, py, r, g.uniform(-3, 3) - (py - base_y) * .2))
    circles.append((cx - 2, top + 18, 15, 4.0))
    _shade_spheres(g, cv, circles, pal)
    return cv


def pine(seed: int, w: int = 48, h: int = 96) -> np.ndarray:
    g = rng(seed, "veg_pine")
    cv = np.zeros((h, w, 4), np.uint8)
    _trunk(cv, w / 2, int(h * .78), h - 1, 3, 6, g)
    tiers = 5
    circles = []
    for i in range(tiers):                                             # chaque étage : rangée de sphères aplaties, décroissante
        t = i / (tiers - 1)
        y = h * .73 - t * h * .6
        half = 17 * (1 - t * .75) + 3
        k = max(2, int(half / 4))
        for j in range(-k, k + 1):
            circles.append((w / 2 + j * (half / max(1, k)) * .9, y + abs(j) * 1.8 + g.uniform(-1, 1), 6.2 - t * 1.5 + g.uniform(-.5, .5), g.uniform(-1, 1) + (tiers - i)))
    circles.append((w / 2, 8, 4.2, 6))
    _shade_spheres(g, cv, circles, PINE_G, .18, 2)
    return cv


def bush(seed: int, kind: str = "green", w: int = 32, h: int = 24) -> np.ndarray:
    g = rng(seed, "veg_bush", kind)
    pal = {"green": LEAF_G, "yellow": LEAF_Y, "autumn": LEAF_A}[kind]
    cv = np.zeros((h, w, 4), np.uint8)
    circles = [(w / 2 + g.uniform(-8, 8), h - 9 + g.uniform(-3, 2), g.uniform(5.5, 8), g.uniform(-2, 2)) for _ in range(5)]
    _shade_spheres(g, cv, circles, pal, .16, 2)
    return cv


def fern(seed: int, w: int = 24, h: int = 20) -> np.ndarray:
    g = rng(seed, "veg_fern")
    cv = np.zeros((h, w, 4), np.uint8)
    pal = LEAF_G
    for k in range(9):
        a = np.pi * (.12 + .76 * k / 8) + g.uniform(-.1, .1)
        ln = g.uniform(8, 13)
        for s in np.linspace(0, ln, int(ln * 2.4)):
            x = w / 2 + np.cos(a) * s * .95
            y = h - 2 - np.sin(a) * s + (s / ln) ** 2 * 5
            xi, yi = int(x), int(y)
            if 0 <= xi < w and 0 <= yi < h:
                tone = 2 + int((1 - s / ln) * 2) + (1 if np.cos(a) < 0 else 0)
                cv[yi, xi, :3] = pal[min(5, tone)]
                cv[yi, xi, 3] = 255
                if int(s) % 2 == 0 and 0 <= yi - 1 < h:
                    cv[yi - 1, xi, :3] = pal[min(5, tone + 1)]
                    cv[yi - 1, xi, 3] = 255
    return _outline(cv, pal[0])


def tallgrass(seed: int, w: int = 20, h: int = 24) -> np.ndarray:
    g = rng(seed, "veg_tall")
    cv = np.zeros((h, w, 4), np.uint8)
    for k in range(7):
        x = int(w / 2 + (k - 3) * 2 + g.integers(-1, 2))
        ln = int(g.integers(12, 22))
        lean = g.uniform(-.25, .25) + (k - 3) * .06
        for j in range(ln):
            xi, yi = int(x + lean * j + (j / ln) ** 2 * lean * 8), h - 1 - j
            if 0 <= xi < w and 0 <= yi < h:
                cv[yi, xi, :3] = LEAF_G[2 if j < ln * .3 else (3 if j < ln * .6 else (4 if j < ln * .85 else 5))]
                cv[yi, xi, 3] = 255
    return cv


def flowers(seed: int, kind: int, w: int = 20, h: int = 20) -> np.ndarray:
    g = rng(seed, "veg_flower", str(kind))
    cols = [("#fbf3dc", "#f6c84c"), ("#f0a0c0", "#fbe090"), ("#a8a8f8", "#fbf3dc"), ("#f8c040", "#c86a20")][kind % 4]
    cv = np.zeros((h, w, 4), np.uint8)
    for k in range(4):
        x = int(w / 2 + (k - 1.5) * 4 + g.integers(-1, 2))
        top = int(g.integers(5, 12))
        for yy in range(top, h):
            cv[yy, x, :3] = LEAF_G[3]
            cv[yy, x, 3] = 255
        for ox, oy in ((0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)):
            if 0 <= x + ox < w and 0 <= top + oy < h:
                cv[top + oy, x + ox, :3] = hex_color(cols[0])
                cv[top + oy, x + ox, 3] = 255
        cv[top, x, :3] = hex_color(cols[1])
        for dx in (-2, 2):
            if 0 <= x + dx < w:
                cv[h - 3, x + dx, :3] = LEAF_G[2]
                cv[h - 3, x + dx, 3] = 255
    return cv


def mushroom(seed: int, w: int = 16, h: int = 14) -> np.ndarray:
    cv = np.zeros((h, w, 4), np.uint8)
    for (cx, r) in ((5, 4), (11, 3)):
        for x in range(cx - 1, cx + 1):
            cv[h - 5:h - 1, x, :3] = hex_color("#e8dcc0"); cv[h - 5:h - 1, x, 3] = 255
        for yy in range(-r, 1):
            for xx in range(-r, r + 1):
                if xx * xx + yy * yy * 1.6 <= r * r:
                    y, x = h - 6 + yy, cx + xx
                    cv[y, x, :3] = hex_color("#c8403c" if (xx + yy) % 3 else "#f8f0e0") if yy < 0 else hex_color("#962c2c"); cv[y, x, 3] = 255
    return _outline(cv, hex_color("#3a1414"))


def _outline(cv: np.ndarray, color) -> np.ndarray:
    a = cv[..., 3] > 0
    pad = np.pad(a, 1)
    edge = a & ~(pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:])
    cv[edge, :3] = color
    return cv


def build_all(seed: int = 42) -> list[Path]:
    out_dir = ASSETS / "sprites" / "veg"
    out_dir.mkdir(parents=True, exist_ok=True)
    sprites: dict[str, np.ndarray] = {}
    for i, kind in enumerate(("green", "green", "yellow", "autumn")):
        sprites[f"tree_{i}"] = tree(seed + i, kind)
    for i in range(3):
        sprites[f"pine_{i}"] = pine(seed + 10 + i)
    for i, kind in enumerate(("green", "yellow", "autumn")):
        sprites[f"bush_{i}"] = bush(seed + 20 + i, kind)
    for i in range(2):
        sprites[f"fern_{i}"] = fern(seed + 30 + i)
        sprites[f"tall_{i}"] = tallgrass(seed + 40 + i)
    for i in range(4):
        sprites[f"flower_{i}"] = flowers(seed + 50 + i, i)
    sprites["mushroom_0"] = mushroom(seed)
    files = []
    for name, arr in sprites.items():
        p = out_dir / f"{name}.png"
        Image.fromarray(arr).save(p, optimize=True)
        files.append(p)
    register("sprite", "vegetation", files, seed, {"count": len(files)})
    return files
