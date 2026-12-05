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
    sprites.update(build_families(seed))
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


# ======================================================================================================================
# Familles d'arbres v2 : silhouettes réellement différentes, troncs irréguliers, racines apparentes, branches visibles entre les
# amas de feuillage, canopées asymétriques. Remplacent tree()/pine() dans build_all().
# ======================================================================================================================

BIRCH = ramp("#2a2624", "#8a867c", "#b4b0a4", "#d8d4c6", "#efece0")
DEAD = ramp("#241e1c", "#3c3532", "#585049", "#756c62", "#948a7e")
REED = ramp("#4a3a1c", "#6c5a2a", "#8a7a3a", "#a8a054")


def _branch(cv: np.ndarray, x0: float, y0: float, x1: float, y1: float, w0: float, w1: float, pal: np.ndarray, moss: bool = False) -> None:
    """Segment épais effilé, éclairé à gauche (3 tons) ; moss colore le flanc ombragé."""
    h, w = cv.shape[:2]
    n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
    for i in range(n + 1):
        t = i / n
        x, y, ww = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, max(1.0, w0 + (w1 - w0) * t)
        yi = int(round(y))
        if not 0 <= yi < h:
            continue
        for xx in range(int(np.floor(x - ww / 2 - 1)), int(np.ceil(x + ww / 2 + 1)) + 1):
            u = (xx + .5 - (x - ww / 2)) / ww
            if 0 <= u <= 1 and 0 <= xx < w:
                tone = 3 if u < .3 else (2 if u < .68 else 1)
                if (yi + xx * 2) % 7 == 0:
                    tone = max(1, tone - 1)
                cv[yi, xx, :3] = pal[tone]
                cv[yi, xx, 3] = 255
                if moss and u > .72 and (yi + xx) % 3 != 0:
                    cv[yi, xx, :3] = LEAF_G[2]


def _trunk2(cv: np.ndarray, g, cx: float, y_top: float, y_bot: float, w_top: float, w_bot: float, pal: np.ndarray, lean: float = 0.0,
            roots: int = 3, knots: int = 2, moss: bool = True) -> list[tuple[float, float]]:
    """Tronc irrégulier : polyligne sinueuse, épaisseur variable, empattement, racines qui s'étalent, nœuds, mousse. Renvoie les points du tronc."""
    pts = []
    n = max(4, int((y_bot - y_top) / 5))
    for i in range(n + 1):
        t = i / n
        pts.append((cx + lean * (1 - t) * 8 + np.sin(t * 5 + g.uniform(0, 1)) * 1.4 + g.uniform(-.5, .5), y_top + (y_bot - y_top) * t))
    for i in range(n):
        t = i / n
        wa = w_top + (w_bot - w_top) * t ** 2.4
        wb = w_top + (w_bot - w_top) * ((i + 1) / n) ** 2.4
        _branch(cv, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1], wa * g.uniform(.92, 1.08), wb, pal, moss)
    bx, by = pts[-1]
    for k in range(roots):                                                  # racines apparentes
        side = -1 if k % 2 == 0 else 1
        ln = g.uniform(5, 11)
        _branch(cv, bx + side * w_bot * .3, by - 3, bx + side * (w_bot * .5 + ln), by + 0.5, 4.2, 1.3, pal)
    for _ in range(knots):
        ky = int(g.uniform(y_top + (y_bot - y_top) * .3, y_bot - 8))
        kx = int(np.interp(ky, [p[1] for p in pts], [p[0] for p in pts]))
        for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
            if 0 <= ky + dy < cv.shape[0] and 0 <= kx + dx < cv.shape[1]:
                cv[ky + dy, kx + dx, :3] = pal[0]
                cv[ky + dy, kx + dx, 3] = 255
    return pts


def _bark_outline(cv: np.ndarray, pal: np.ndarray) -> None:
    a = cv[..., 3] > 0
    pad = np.pad(a, 1)
    edge = a & ~(pad[:-2, 1:-1] & pad[2:, 1:-1] & pad[1:-1, :-2] & pad[1:-1, 2:])
    cv[edge, :3] = pal[0]


def oak(seed: int, kind: str = "green", w: int = 96, h: int = 104) -> np.ndarray:
    """Chêne : tronc épais, fourche visible, canopée large et asymétrique avec une trouée."""
    g = rng(seed, "oak", kind)
    pal = {"green": LEAF_G, "yellow": LEAF_Y, "autumn": LEAF_A}[kind]
    cv = np.zeros((h, w, 4), np.uint8)
    cx = w / 2 + g.uniform(-3, 3)
    lean = g.uniform(-.6, .6)
    pts = _trunk2(cv, g, cx, h * .5, h - 2, 8, 15, BARK2, lean)
    fx, fy = pts[0]
    for side in (-1, 1):                                                    # fourche
        _branch(cv, fx, fy + 4, fx + side * g.uniform(12, 20), fy - g.uniform(10, 18), 5.5, 2.2, BARK2)
    _bark_outline(cv, BARK2)
    circles = []
    ox = g.uniform(-9, 9)
    for i in range(int(g.integers(11, 14))):
        a = g.uniform(0, 2 * np.pi)
        rr = g.uniform(.2, 1) ** .8
        px = cx + ox + np.cos(a) * rr * 34
        py = h * .33 + np.sin(a) * rr * 17 - 2
        if abs(px - cx) < 6 and py > h * .42:
            continue
        circles.append((px, py, g.uniform(10, 16) * (1 - .2 * rr), g.uniform(-3, 4) - (py - h * .33) * .15))
    circles.append((cx + ox * .5, h * .27, 15, 5.0))
    _shade_spheres(g, cv, circles, pal, .16, 3)
    return cv


def birch(seed: int, w: int = 56, h: int = 100) -> np.ndarray:
    """Bouleau : tronc blanc fin marqué de traits noirs, couronne haute, légère et claire."""
    g = rng(seed, "birch")
    cv = np.zeros((h, w, 4), np.uint8)
    cx = w / 2
    pts = _trunk2(cv, g, cx, h * .35, h - 2, 3.4, 6, BIRCH, g.uniform(-.8, .8), 2, 0, False)
    for (x, y) in pts[1:]:                                                  # marques horizontales noires
        if g.random() < .8:
            xi, yi = int(x + g.integers(-1, 2)), int(y)
            for dx in range(-1, 2):
                if 0 <= xi + dx < w:
                    cv[yi, xi + dx, :3] = BIRCH[0]
    for side in (-1, 1):
        _branch(cv, pts[1][0], pts[1][1] + 4, pts[1][0] + side * 10, pts[1][1] - 6, 2.4, 1.2, BIRCH)
    _bark_outline(cv, BIRCH)
    circles = []
    for i in range(int(g.integers(6, 9))):
        a = g.uniform(0, 2 * np.pi)
        rr = g.uniform(.1, 1)
        circles.append((cx + np.cos(a) * rr * 15 + pts[1][0] - cx, h * .27 + np.sin(a) * rr * 20, g.uniform(6, 10), g.uniform(-2, 3)))
    _shade_spheres(g, cv, circles, LEAF_Y, .22, 2)
    return cv


def willow(seed: int, w: int = 100, h: int = 96) -> np.ndarray:
    """Saule pleureur : dôme bas et rideau de lanières qui retombent presque au sol."""
    g = rng(seed, "willow")
    cv = np.zeros((h, w, 4), np.uint8)
    cx = w / 2
    pts = _trunk2(cv, g, cx, h * .45, h - 2, 8, 14, BARK2, g.uniform(-.5, .5), 3, 2)
    _bark_outline(cv, BARK2)
    circles = [(cx + g.uniform(-17, 17), h * .3 + g.uniform(-3, 7), g.uniform(11, 16), g.uniform(-2, 3)) for _ in range(9)]
    _shade_spheres(g, cv, circles, LEAF_G, .14, 3)
    for k in range(34):                                                     # lanières
        x = int(cx + g.uniform(-38, 38))
        ytop = int(h * .3 + 8 + abs(x - cx) * .05)
        ln = int(g.uniform(14, 34))
        for j in range(ln):
            yy = ytop + j
            xx = x + int(np.sin(j * .25 + k) * 1.2)
            if 0 <= yy < h and 0 <= xx < w and cv[yy, xx, 3] == 0:
                cv[yy, xx, :3] = LEAF_G[2 if j < ln * .5 else (3 if j < ln * .85 else 4)]
                cv[yy, xx, 3] = 255
    return cv


def spruce(seed: int, w: int = 52, h: int = 112) -> np.ndarray:
    """Épicéa : fuseau étroit, étages nombreux et irréguliers."""
    g = rng(seed, "spruce")
    cv = np.zeros((h, w, 4), np.uint8)
    _trunk2(cv, g, w / 2, h * .82, h - 2, 3, 6, BARK2, 0, 2, 0, False)
    _bark_outline(cv, BARK2)
    tiers = 8
    circles = []
    for i in range(tiers):
        t = i / (tiers - 1)
        y = h * .8 - t * h * .72
        half = 16 * (1 - t * .85) + 2.5
        k = max(1, int(half / 3.4))
        for j in range(-k, k + 1):
            circles.append((w / 2 + j * (half / k) * .95 + g.uniform(-1, 1), y + abs(j) * 1.4 + g.uniform(-1, 1), 5.2 - t * 1.8 + g.uniform(-.4, .4), g.uniform(-1, 1) + (tiers - i) * .6))
    circles.append((w / 2, 5, 3.4, 6))
    _shade_spheres(g, cv, circles, PINE_G, .2, 2)
    return cv


def dead_tree(seed: int, w: int = 72, h: int = 88) -> np.ndarray:
    """Arbre mort : tronc tordu, branches nues qui se divisent, gris délavé."""
    g = rng(seed, "dead")
    cv = np.zeros((h, w, 4), np.uint8)
    cx = w / 2
    pts = _trunk2(cv, g, cx, h * .42, h - 2, 4.5, 11, DEAD, g.uniform(-1, 1), 4, 3, False)
    tips = [(pts[0][0], pts[0][1])]
    for _ in range(3):
        nxt = []
        for (x, y) in tips:
            for side in (-1, 1):
                if g.random() < .85:
                    nx, ny = x + side * g.uniform(6, 14), y - g.uniform(8, 16)
                    _branch(cv, x, y + 3, nx, ny, 3.2 - _ * .8, 1.2, DEAD)
                    nxt.append((nx, ny))
        tips = nxt[:6]
    _bark_outline(cv, DEAD)
    return cv


def reeds(seed: int, w: int = 24, h: int = 40) -> np.ndarray:
    g = rng(seed, "reeds")
    cv = np.zeros((h, w, 4), np.uint8)
    for k in range(7):
        x = int(w / 2 + (k - 3) * 2.6 + g.integers(-1, 2))
        ln = int(g.uniform(22, 38))
        lean = g.uniform(-.2, .2)
        for j in range(ln):
            xi, yi = int(x + lean * j), h - 1 - j
            if 0 <= xi < w and 0 <= yi < h:
                cv[yi, xi, :3] = LEAF_G[3 if j < ln * .8 else 5]
                cv[yi, xi, 3] = 255
        if k % 2 == 0:                                                      # épi brun
            for j in range(ln - 6, ln):
                xi, yi = int(x + lean * j), h - 1 - j
                for dx in (0, 1):
                    if 0 <= xi + dx < w and 0 <= yi < h:
                        cv[yi, xi + dx, :3] = REED[1 if dx else 2]
                        cv[yi, xi + dx, 3] = 255
    return cv


def berry_bush(seed: int, w: int = 32, h: int = 26) -> np.ndarray:
    g = rng(seed, "berry")
    cv = bush(seed, "green", w, h)
    ys, xs = np.nonzero(cv[..., 3])
    for _ in range(9):
        i = int(g.integers(len(ys)))
        for dx, dy in ((0, 0), (1, 0), (0, 1), (1, 1)):
            if 0 <= ys[i] + dy < h and 0 <= xs[i] + dx < w:
                cv[ys[i] + dy, xs[i] + dx, :3] = (200, 52, 60) if dx + dy else (240, 120, 120)
    return cv


def stump(seed: int, w: int = 28, h: int = 18) -> np.ndarray:
    g = rng(seed, "stump")
    cv = np.zeros((h, w, 4), np.uint8)
    for y in range(h - 9, h - 1):
        for x in range(5, w - 5):
            cv[y, x, :3] = BARK2[2 if x < w / 2 else 1]
            cv[y, x, 3] = 255
    for y in range(h - 12, h - 8):
        for x in range(6, w - 6):
            if ((x - w / 2) / (w / 2 - 6)) ** 2 + ((y - (h - 10)) / 2.6) ** 2 <= 1:
                cv[y, x, :3] = (176, 140, 98) if (x + y) % 5 else (140, 106, 72)
                cv[y, x, 3] = 255
    for x in range(3, 8):
        _branch(cv, 6, h - 3, 3, h - 1, 3, 1.5, BARK2)
        _branch(cv, w - 6, h - 3, w - 3, h - 1, 3, 1.5, BARK2)
    _bark_outline(cv, BARK2)
    return cv


def build_families(seed: int = 42) -> dict[str, np.ndarray]:
    out: dict[str, np.ndarray] = {}
    for i, kind in enumerate(("green", "green", "yellow", "autumn")):
        out[f"oak_{i}"] = oak(seed + i, kind)
    for i in range(3):
        out[f"birch_{i}"] = birch(seed + 10 + i)
    out["willow_0"] = willow(seed + 20)
    for i in range(3):
        out[f"spruce_{i}"] = spruce(seed + 30 + i)
    for i in range(2):
        out[f"dead_{i}"] = dead_tree(seed + 40 + i)
    out["reeds_0"] = reeds(seed + 50)
    out["reeds_1"] = reeds(seed + 51)
    out["berry_0"] = berry_bush(seed + 52)
    out["crops_0"] = crops(seed + 54, "cabbage")
    out["crops_1"] = crops(seed + 55, "carrot")
    out["stump_0"] = stump(seed + 53)
    return out


def crops(seed: int, kind: str, w: int = 40, h: int = 22) -> np.ndarray:
    """Rangée de légumes sur une butte de terre : choux (têtes rondes à feuilles claires) ou carottes (fanes touffues)."""
    g = rng(seed, "crops", kind)
    cv = np.zeros((h, w, 4), np.uint8)
    for y in range(h - 5, h - 1):
        for x in range(2, w - 2):
            cv[y, x, :3] = (92, 66, 48) if y > h - 4 else (118, 86, 62)
            cv[y, x, 3] = 255
    pal = LEAF_G if kind == "cabbage" else LEAF_Y
    n = 4
    for i in range(n):
        cx = 6 + i * (w - 12) / (n - 1)
        if kind == "cabbage":
            _shade_spheres(g, cv, [(cx, h - 10, 6.5, 0.0), (cx - 1, h - 12, 3.2, 3.0)], pal, .1, 2)
        else:
            for k in range(5):
                for j in range(int(g.integers(6, 11))):
                    xx, yy = int(cx + (k - 2) * 1.2 + (k - 2) * j * .12), h - 6 - j
                    if 0 <= yy < h and 0 <= xx < w:
                        cv[yy, xx, :3] = pal[2 + (j > 5)]
                        cv[yy, xx, 3] = 255
    return _outline(cv, hex_color("#26301c"))
