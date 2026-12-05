"""Générateurs de textures pixel art répétables. Chaque générateur renvoie les canaux d'un matériau à la résolution réelle
(16, 32, 64 ou 128 px) : albedo (couleurs de palette, jamais interpolées), height (analytique, pas une conversion de gris),
roughness, et éventuellement emission / metallic."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable

import numpy as np

from ..core import apply_ramp, fbm, ramp, rng

GRASS = ramp("#1e4a2c", "#2c6a36", "#3a7d3c", "#4e9444", "#6bab50", "#8cc468")
GRASS_DRY = ramp("#4a4a24", "#66672e", "#85853a", "#a5a54a", "#c4c25e", "#dedb7e")
DIRT = ramp("#3b2a22", "#523a2c", "#6b4c38", "#876248", "#a47c5a", "#c19b73")
SAND = ramp("#a8895a", "#c4a672", "#dcc08c", "#ecd6a2", "#f6e8bc")
STONE = ramp("#3a3640", "#4f4a52", "#6a6460", "#868078", "#a39b8e", "#c2b9a6")
CLIFF = ramp("#2c2630", "#40363a", "#594a46", "#745f56", "#927a68", "#b09882")
BRICK = ramp("#4a2e32", "#6a3c38", "#8a4c40", "#a85f4c", "#c47a5e")
PLASTER = ramp("#b8a88c", "#d0c2a2", "#e4d8b8", "#f2e8cc", "#fbf3dc")
TIMBER = ramp("#2a1a16", "#40281e", "#583a2a", "#704c36")
ROOF_TEAL = ramp("#1c3c4c", "#285468", "#356c80", "#478498", "#62a0b0", "#8cc0c8")
ROOF_TERRA = ramp("#5a2a24", "#7c3a2c", "#9c4c34", "#b8603e", "#d27c50", "#e8a070")
WOOD = ramp("#3a261c", "#523624", "#6c4a30", "#866240", "#a07c52")
MORTAR = (62, 56, 62)


@dataclass
class Channels:
    albedo: np.ndarray                      # (S, S, 3) uint8
    height: np.ndarray                      # (S, S) float [0, 1]
    roughness: np.ndarray                   # (S, S) float [0, 1]
    emission: np.ndarray | None = None      # (S, S, 3) uint8
    metallic: np.ndarray | None = None      # (S, S) float [0, 1]
    normal_strength: float = 2.0
    meta: dict = field(default_factory=dict)


def _wrap_set(a: np.ndarray, x: int, y: int, v) -> None:
    a[y % a.shape[0], x % a.shape[1]] = v





def _voronoi(g: np.random.Generator, size: int, k: int) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Cellules de Voronoï répétables : distance au plus proche, au second, identifiant et décalage (dx, dy) au centre."""
    cell = size / k
    pts = [((i + .2 + .6 * g.random()) * cell, (j + .2 + .6 * g.random()) * cell) for j in range(k) for i in range(k)]
    ys, xs = np.mgrid[0:size, 0:size] + .5
    d1 = np.full((size, size), 1e9)
    d2 = np.full((size, size), 1e9)
    ident = np.zeros((size, size), int)
    ox = np.zeros((size, size))
    oy = np.zeros((size, size))
    for pid, (px, py) in enumerate(pts):
        for sx in (-size, 0, size):
            for sy in (-size, 0, size):
                dx, dy = xs - (px + sx), ys - (py + sy)
                d = np.hypot(dx, dy)
                closer = d < d1
                second = (~closer) & (d < d2)
                d2 = np.where(closer, d1, np.where(second, d, d2))
                ident = np.where(closer, pid, ident)
                ox = np.where(closer, dx, ox)
                oy = np.where(closer, dy, oy)
                d1 = np.where(closer, d, d1)
    return d1, d2, ident, ox, oy




def brick(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "brick")
    rows, bw = size // 8, size // 2
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    for r in range(rows):
        off = (r % 2) * (bw // 2)
        for c in range(2 + 1):
            tone = float(g.random())
            for y in range(r * 8, r * 8 + 8):
                for x in range(c * bw - off, (c + 1) * bw - off):
                    mortar = (y - r * 8) == 7 or x == c * bw - off + bw - 1
                    xx = x % size
                    if mortar:
                        alb[y, xx] = STONE[3]
                        h[y, xx] = 0
                    else:
                        lt = np.clip(.25 + .55 * tone + (.12 if y - r * 8 < 2 else 0) - (.1 if y - r * 8 > 5 else 0), 0, .999)
                        alb[y, xx] = BRICK[int(lt * len(BRICK))]
                        h[y, xx] = 1
    return Channels(alb, h, np.full((size, size), .85), normal_strength=2.8)


def plaster_timber(seed: int, size: int = 64) -> Channels:
    """Panneau de colombage : plâtre crème entouré de poutres, avec une croix de Saint-André (64 px = 2 unités du monde)."""
    g = rng(seed, "plaster_timber")
    n = fbm(g, size, 4, 3)
    alb = apply_ramp(np.clip(.35 + .5 * n, 0, .999), PLASTER).copy()
    h = .4 + .2 * n
    beam = np.zeros((size, size), bool)
    b = size // 16
    beam[:b, :] = beam[-b:, :] = True
    beam[:, :b] = beam[:, -b:] = True
    for i in range(size):                                  # diagonales
        for w in range(b - 1):
            beam[i, (i + w) % size] = True
            beam[i, (size - 1 - i + w) % size] = True
    grain = tileable = fbm(g, size, 8, 2)
    wood = apply_ramp(np.clip(.2 + .8 * grain, 0, .999), TIMBER)
    alb[beam] = wood[beam]
    h[beam] = .9
    return Channels(alb, np.clip(h, 0, 1), np.where(beam, .8, .95), normal_strength=2.4)


def _roof(seed: int, size: int, pal: np.ndarray, tag: str) -> Channels:
    g = rng(seed, tag)
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    th, tw = 4, 8
    for r in range(size // th):
        off = (r % 2) * (tw // 2)
        for c in range(size // tw + 1):
            tone = float(g.random())
            for y in range(th):
                for x in range(tw):
                    xx = (c * tw + x - off) % size
                    yy = (r * th + y) % size
                    curve = abs(x - tw / 2 + .5) / (tw / 2)         # bord inférieur arrondi : écaille
                    bottom = y >= th - 1 - int(curve * 1.5)
                    lt = np.clip(.25 + .5 * tone + (.18 if y == 0 else 0) - (.28 if bottom else 0), 0, .999)
                    alb[yy, xx] = pal[int(lt * len(pal))]
                    h[yy, xx] = .2 if bottom else .7 + .1 * (y == 0)
    return Channels(alb, h, np.full((size, size), .6), normal_strength=2.6)


def roof_teal(seed: int, size: int = 32) -> Channels:
    return _roof(seed, size, ROOF_TEAL, "roof_teal")


def roof_terracotta(seed: int, size: int = 32) -> Channels:
    return _roof(seed, size, ROOF_TERRA, "roof_terracotta")


def wood_planks(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "planks")
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    pw = 8
    grain = fbm(g, size, 6, 2)
    for p in range(size // pw):
        tone = float(g.random())
        for x in range(pw):
            for y in range(size):
                gap = x == pw - 1
                yy = (y + p * 7) % size
                v = np.clip(.2 + .45 * tone + .35 * (grain[yy, (p * pw + x) % size] - .5) + (.1 if x == 0 else 0), 0, .999)
                alb[y, p * pw + x] = WOOD[0] if gap else WOOD[int(v * len(WOOD))]
                h[y, p * pw + x] = 0 if gap else .8
        for y in (2, size - 3):                            # clous
            alb[y, p * pw + 3] = STONE[1]
    return Channels(alb, h, np.full((size, size), .85), normal_strength=2.2)


def crystal(seed: int, size: int = 32) -> Channels:
    """Cristal émissif : facettes de Voronoï bleu-violet dont le cœur brille (démonstration du canal d'émission)."""
    g = rng(seed, "crystal")
    d1, d2, ident, ox, oy = _voronoi(g, size, 4)
    tone = g.random(16)[ident]
    pal = ramp("#2a1c5a", "#42308a", "#5e48b8", "#8068e0", "#a890f8", "#d0c0ff")
    lit = np.clip(.2 + .6 * tone + .2 * (1 - np.clip((d2 - d1) / 3, 0, 1)), 0, .999)
    alb = apply_ramp(lit, pal)
    core = np.clip(1 - d1 / (size / 4), 0, 1)
    emi = np.stack([(core * 110 * tone).astype(np.uint8), (core * 80 * tone).astype(np.uint8), (core * 255 * tone).astype(np.uint8)], -1)
    return Channels(alb, np.clip((d2 - d1) / 4, 0, 1), np.full((size, size), .25), emission=emi, metallic=np.full((size, size), .2), normal_strength=3.0)


REGISTRY: dict[str, tuple[Callable[..., Channels], int, str]] = {
    "brick": (brick, 32, "briques"),
    "plaster_timber": (plaster_timber, 64, "colombage"),
    "roof_teal": (roof_teal, 32, "toit de tuiles bleu-vert"),
    "roof_terracotta": (roof_terracotta, 32, "toit de tuiles terre cuite"),
    "wood_planks": (wood_planks, 32, "planches"),
    "crystal": (crystal, 32, "cristal émissif"),
}


LEAF = ramp("#1f4a2a", "#285a2e", "#336c34", "#427f3a", "#54964a", "#6cae58")
LEAF_AUTUMN = ramp("#4a1c1c", "#7a2e1e", "#a84a22", "#cf7228", "#e8a038", "#f6d060")
BARK = ramp("#241812", "#382620", "#4e382c", "#684c3a", "#82604a")


def leaves(seed: int, size: int = 32) -> Channels:
    """Feuillage : amas de Voronoï éclairés par le haut (reflets en haut de chaque touffe, ombre dessous)."""
    g = rng(seed, "leaves")
    d1, d2, ident, ox, oy = _voronoi(g, size, 4)
    tone = g.random(16)[ident]
    r = size / 4 / 2
    lit = np.clip(.42 + .22 * tone - .3 * np.clip(oy / r, -1, 1) + .1 * np.clip(1 - d1 / r, 0, 1), 0, .999)
    alb = apply_ramp(lit, LEAF).copy()
    alb[(d2 - d1) < .9] = LEAF[0]
    return Channels(alb, np.clip((d2 - d1) / 4, 0, 1), np.full((size, size), .9), normal_strength=2.0)


def bark(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "bark")
    n = fbm(g, size, 4, 2)
    x = np.arange(size)[None, :] / size
    t = np.clip(.5 + .3 * np.sin(2 * np.pi * (x * 5 + n * .8)) + .2 * (n - .5), 0, .999)
    return Channels(apply_ramp(t, BARK), t, np.full((size, size), .95), normal_strength=2.4)


REGISTRY["leaves"] = (leaves, 32, "feuillage")
REGISTRY["bark"] = (bark, 32, "écorce")


# ======================================================================================================================
# Génération v2 : pixel art structuré. Principes : palettes courtes, lumière unique venant du haut-gauche, amas de pixels
# (pas de bruit pixel par pixel), dégradés par tramage ordonné (Bayer), contours sombres, détails posés à la main (brins, cailloux, joints).
# ======================================================================================================================

_BAYER4 = np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) / 16.0


def _bayer(size: int) -> np.ndarray:
    return np.tile(_BAYER4, (size // 4 + 1, size // 4 + 1))[:size, :size]


def _dither(t: np.ndarray, lo: int, hi: int) -> np.ndarray:
    """Indice de palette entre lo et hi par tramage ordonné d'un champ continu t dans [0, 1] (transitions pixel art)."""
    size = t.shape[0]
    v = lo + t * (hi - lo)
    return np.clip(np.floor(v + _bayer(size) - .5 + .5), lo, hi).astype(int)


def _poisson(g: np.random.Generator, size: int, min_dist: float, tries: int = 400) -> list[tuple[int, int]]:
    pts: list[tuple[int, int]] = []
    for _ in range(tries):
        x, y = int(g.integers(size)), int(g.integers(size))
        ok = True
        for px, py in pts:
            dx, dy = min(abs(x - px), size - abs(x - px)), min(abs(y - py), size - abs(y - py))
            if dx * dx + dy * dy < min_dist * min_dist:
                ok = False
                break
        if ok:
            pts.append((x, y))
    return pts


def _put(a: np.ndarray, x: int, y: int, v) -> None:
    a[y % a.shape[0], x % a.shape[1]] = v


GRASS2 = ramp("#264c2c", "#33603a", "#437640", "#568c48", "#71a654")
DIRT2 = ramp("#463226", "#5c4232", "#765640", "#926f52", "#b08c68")
SAND2 = ramp("#b8966a", "#d2b484", "#e4ca9a", "#f0dcae", "#fbefca")
STONE2 = ramp("#2e2a36", "#454050", "#5e5864", "#7a737a", "#9a929a", "#bab2b0")
CLIFF2 = ramp("#2a232c", "#3e3338", "#574743", "#705d55", "#8c7768", "#a8927e")


def _stroke(alb, h, x, y, ln, lean, cols):
    for j in range(ln):
        _put(alb, x + (lean if j >= ln // 2 else 0), y - j, cols[min(len(cols) - 1, j * len(cols) // ln)])
        h[(y - j) % h.shape[0], (x + (lean if j >= ln // 2 else 0)) % h.shape[1]] = min(1.0, .35 + .12 * j)


def grass_v2(seed: int, size: int = 64, flowers: bool = False, dry: bool = False) -> Channels:
    g = rng(seed, "grass_v2", str(flowers), str(dry))
    pal = np.array([[int(c * .92 + (30 if dry else 0)), int(c2 * .96), int(c3 * (.7 if dry else 1))] for c, c2, c3 in GRASS2], np.uint8) if dry else GRASS2
    low = fbm(g, size, 2, 2)
    alb = pal[_dither(np.clip(.25 + low * .75, 0, 1), 1, 3)].copy()
    h = low * .3
    for (x, y) in _poisson(g, size, 6.6):                      # touffes : 3 à 5 brins en éventail, ombre à la base, pointe claire
        n = int(g.integers(3, 6))
        for k in range(n):
            ox = k - n // 2
            ln = int(g.integers(3, 7)) - abs(ox)
            if ln < 2:
                continue
            _stroke(alb, h, x + ox, y, ln, int(np.sign(ox)), [pal[0], pal[3], pal[4]] if ln > 3 else [pal[1], pal[4]])
        _put(alb, x + 1, y + 1, pal[0])
    if flowers:
        for (x, y) in _poisson(g, size, 11)[:7]:
            col = [(250, 250, 240), (250, 214, 84), (240, 140, 180), (170, 170, 250)][int(g.integers(4))]
            _put(alb, x, y - 3, col); _put(alb, x - 1, y - 3, col); _put(alb, x, y - 2, (60, 100, 60)); _put(alb, x, y - 1, pal[1])
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .95), normal_strength=1.1)


def dirt_v2(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "dirt_v2")
    low = fbm(g, size, 3, 2)
    alb = DIRT2[_dither(np.clip(.1 + low * .9, 0, 1), 1, 3)].copy()
    h = low * .5
    for (x, y) in _poisson(g, size, 6.5):                      # cailloux : lumière en haut à gauche, ombre en bas à droite
        w = int(g.integers(2, 4))
        for dx in range(w):
            _put(alb, x + dx, y, DIRT2[4]); h[y % size, (x + dx) % size] = 1
            _put(alb, x + dx, y + 1, DIRT2[2]); h[(y + 1) % size, (x + dx) % size] = .8
        _put(alb, x + w, y + 1, DIRT2[0]); _put(alb, x + 1, y + 2, DIRT2[0])
    for _ in range(size // 2):
        _put(alb, int(g.integers(size)), int(g.integers(size)), DIRT2[0])
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .93), normal_strength=2.0)


def sand_v2(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "sand_v2")
    n = fbm(g, size, 2, 2)
    yy = (np.arange(size)[:, None] + n * 9) % 8
    alb = SAND2[np.clip(np.where(yy < 1, 4, np.where(yy < 2, 3, np.where(yy < 5, 2, np.where(yy < 6, 1, 2)))), 0, 4)].copy()
    h = np.where(yy < 2, 1.0, np.where(yy < 6, .4, .1)) * np.ones((size, size))
    for _ in range(size):
        _put(alb, int(g.integers(size)), int(g.integers(size)), SAND2[0])
    return Channels(alb, h, np.full((size, size), .9), normal_strength=1.4)


def cobble_v2(seed: int, size: int = 32, cells: int = 4) -> Channels:
    g = rng(seed, "cobble_v2")
    d1, d2, ident, ox, oy = _voronoi(g, size, cells)
    tone = (g.random(cells * cells) * 2.2 + 1.8)[ident]                 # teinte de base de chaque pierre : 1,8 à 4
    edge = d2 - d1
    r = size / cells / 2
    light = -(ox + oy) / (r * 1.4)                                      # > 0 : face tournée vers le haut-gauche
    idx = np.floor(tone + np.where(edge < 3.2, np.clip(light, -1, 1) * 1.2, 0)).astype(int)
    idx = np.clip(idx, 0, 5)
    alb = STONE2[idx].copy()
    alb[edge < 1.6] = STONE2[0]                                         # joint
    for k in range(cells * cells):                                      # éclats clairs sur chaque pierre
        m = np.argwhere((ident == k) & (edge > 3))
        if len(m):
            for _ in range(2):
                y, x = m[int(g.integers(len(m)))]
                alb[y, x] = STONE2[min(5, int(tone[y, x]) + 2)]
    h = np.clip(edge / 5.0, 0, 1)
    return Channels(alb, h, np.where(edge < 1.6, 1.0, .8), normal_strength=2.6)




REGISTRY["grass"] = (grass_v2, 64, "herbe")
REGISTRY["grass_flowers"] = (lambda seed, size=64: grass_v2(seed, size, flowers=True), 64, "herbe fleurie")
REGISTRY["grass_dry"] = (lambda seed, size=64: grass_v2(seed, size, dry=True), 64, "herbe sèche")
REGISTRY["dirt"] = (dirt_v2, 32, "terre")
REGISTRY["sand"] = (sand_v2, 32, "sable")
REGISTRY["cobble"] = (cobble_v2, 32, "pavés")


def _chunks(seed: int, tag: str, pal: np.ndarray, size: int, cells: int, squash: float) -> Channels:
    """Blocs irréguliers éclairés par le haut-gauche ; squash < 1 les étire à l'horizontale (strates)."""
    g = rng(seed, tag)
    d1, d2, ident, ox, oy = _voronoi(g, size, cells)
    # distance anisotrope : on recalcule sur des offsets étirés pour des blocs plus larges que hauts
    d1b = np.hypot(ox * squash, oy)
    tone = (g.random(cells * cells) * 2.0 + 1.6)[ident]
    edge = (d2 - d1)
    r = size / cells / 2
    light = -(ox * .6 + oy) / (r * 1.2)
    idx = np.clip(np.floor(tone + np.where(edge < 3.4, np.clip(light, -1, 1) * 1.3, 0)), 0, len(pal) - 1).astype(int)
    alb = pal[idx].copy()
    alb[edge < 1.5] = pal[0]
    for k in range(cells * cells):
        m = np.argwhere((ident == k) & (edge > 3))
        if len(m):
            for _ in range(3):
                y, x = m[int(g.integers(len(m)))]
                alb[y, x] = pal[min(len(pal) - 1, int(tone[y, x]) + 2)]
    del d1b
    return Channels(alb, np.clip(edge / 5, 0, 1), np.where(edge < 1.5, 1.0, .85), normal_strength=2.6)


def cliff_v3(seed: int, size: int = 32) -> Channels:
    return _chunks(seed, "cliff_v3", CLIFF2, size, 3, .6)


REGISTRY["cliff"] = (cliff_v3, 32, "falaise")


# ---- v3 : pavés irréguliers (formes, tailles, orientations, fissures, teintes, mousse), herbe et terre plus calmes ----

STONE_WARM = ramp("#3a342e", "#4e463e", "#675d52", "#827666", "#9c8f7c")
STONE_COOL = ramp("#2e3238", "#3f444c", "#585e66", "#737a80", "#8e959a")
STONE_RUST = ramp("#3c302a", "#52423a", "#6c5848", "#887260", "#a08a74")
MOSS = ramp("#26402a", "#355a34", "#467540", "#5e9050")
MORTAR3 = (44, 38, 36)


def _stones(g: np.random.Generator, size: int, n: int) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """Pierres de tailles, étirements et orientations variés : distance anisotrope pondérée, raccord périodique.
    Renvoie (d1, d2, id, u, v) avec (u, v) la position locale dans le repère de la pierre, normalisée par son rayon."""
    sites = []
    for j in range(n):
        for i in range(n):
            sites.append(((i + .15 + .7 * g.random()) * size / n, (j + .15 + .7 * g.random()) * size / n,
                          g.uniform(0, np.pi), g.uniform(.75, 1.7), g.uniform(.8, 1.25)))
    ys, xs = np.mgrid[0:size, 0:size] + .5
    d1 = np.full((size, size), 1e9)
    d2 = np.full((size, size), 1e9)
    ident = np.zeros((size, size), int)
    uu = np.zeros((size, size))
    vv = np.zeros((size, size))
    for sid, (px, py, ang, stretch, scale) in enumerate(sites):
        ca, sa = np.cos(ang), np.sin(ang)
        for sx in (-size, 0, size):
            for sy in (-size, 0, size):
                dx, dy = xs - (px + sx), ys - (py + sy)
                u = (dx * ca + dy * sa) / stretch
                v = (-dx * sa + dy * ca) * stretch
                d = np.hypot(u, v) / scale
                closer = d < d1
                second = (~closer) & (d < d2)
                d2 = np.where(closer, d1, np.where(second, d, d2))
                ident = np.where(closer, sid, ident)
                uu = np.where(closer, dx, uu)
                vv = np.where(closer, dy, vv)
                d1 = np.where(closer, d, d1)
    return d1, d2, ident, uu, vv


def cobble_v3(seed: int, size: int = 32, n: int = 4) -> Channels:
    g = rng(seed, "cobble_v3")
    d1, d2, ident, ox, oy = _stones(g, size, n)
    edge = d2 - d1
    pals = [STONE_WARM, STONE_COOL, STONE_RUST]
    which = g.integers(0, 3, n * n)
    tone = g.uniform(1.4, 2.8, n * n)
    alb = np.zeros((size, size, 3), np.uint8)
    r = size / n / 2
    light = np.clip(-(ox + oy) / (r * 1.5), -1, 1)                        # lumière haut-gauche, contraste modéré (pas d'aspect métallique)
    for k in range(n * n):
        m = ident == k
        idx = np.clip(np.floor(tone[k] + np.where(edge < 3.0, light * .9, 0)), 0, 4).astype(int)
        alb[m] = pals[which[k]][idx][m]
    alb[edge < 1.4] = MORTAR3
    # fissures : marches aléatoires sombres à l'intérieur de quelques pierres
    for k in g.choice(n * n, size=max(2, n * n // 4), replace=False):
        pts = np.argwhere((ident == k) & (edge > 4))
        if len(pts):
            y, x = pts[int(g.integers(len(pts)))]
            for _ in range(int(g.integers(4, 8))):
                if ident[y % size, x % size] == k:
                    alb[y % size, x % size] = pals[which[k]][0]
                x += int(g.integers(-1, 2)); y += 1
    # mousse : dans les joints et sur le bas des pierres, par plaques (bruit basse fréquence tramé)
    patch = fbm(g, size, 2, 2)
    moss_zone = ((edge < 3.0) | (light > .6)) & (patch > .62)
    midx = _dither(np.clip((patch - .5) * 4, 0, 1), 0, 3)
    alb[moss_zone & (_bayer(size) < np.clip((patch - .6) * 5, 0, 1))] = MOSS[midx][moss_zone & (_bayer(size) < np.clip((patch - .6) * 5, 0, 1))]
    h = np.clip(edge / 5.0, 0, 1)
    return Channels(alb, h, np.where(edge < 1.4, 1.0, .92), normal_strength=1.5)


def grass_v3(seed: int, size: int = 64, flowers: bool = False, dry: bool = False) -> Channels:
    g = rng(seed, "grass_v3", str(flowers), str(dry))
    pal = GRASS2 if not dry else np.array([[min(255, int(r * .95 + 28)), int(gc * .98), int(b * .72)] for r, gc, b in GRASS2], np.uint8)
    low = fbm(g, size, 2, 2)
    alb = pal[_dither(np.clip(.3 + low * .6, 0, 1), 1, 3)].copy()
    h = low * .3
    for (x, y) in _poisson(g, size, 9.0):                                # peu de touffes, plus lisibles
        n = int(g.integers(3, 6))
        for k in range(n):
            ox = k - n // 2
            ln = int(g.integers(4, 8)) - abs(ox)
            if ln >= 2:
                _stroke(alb, h, x + ox, y, ln, int(np.sign(ox)), [pal[1], pal[3], pal[4]] if ln > 3 else [pal[2], pal[4]])
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), 1.0), normal_strength=.8)


REGISTRY["cobble"] = (cobble_v3, 32, "pavés irréguliers")
REGISTRY["grass"] = (grass_v3, 64, "herbe")
REGISTRY["grass_dry"] = (lambda seed, size=64: grass_v3(seed, size, dry=True), 64, "herbe sèche")
REGISTRY["grass_flowers"] = (lambda seed, size=64: grass_v3(seed, size, flowers=True), 64, "herbe fleurie")


# ======================================================================================================================
# Forêt : sol de sous-bois (mousse, litière de feuilles), écorce structurée, écorce de bouleau.
# ======================================================================================================================

HUMUS = ramp("#1a1c14", "#262a1c", "#343a24", "#46502e")
MOSS_F = ramp("#1e3420", "#2a4a28", "#3a6232", "#4e7e3e", "#6a9c4c")
LITTER = ramp("#2a1c14", "#40281a", "#58381e", "#74502a", "#8e6a38")
OLIVE = ramp("#2c3220", "#3c4426", "#50582e")
BARK3 = ramp("#17100e", "#2a1d18", "#42302a", "#5c4538", "#7c5e4a", "#9a7a62")
BIRCH3 = ramp("#1c1a18", "#8c887e", "#b8b4a8", "#dcd8ca", "#f0ece0")


def _blobs(g, size: int, scale: int, thr: float, seedoff: int = 0) -> np.ndarray:
    return fbm(g, size, scale, 3) > thr


def moss_floor(seed: int, size: int = 64) -> Channels:
    g = rng(seed, "moss_floor")
    n = fbm(g, size, 3, 2)
    alb = HUMUS[_dither(np.clip(.2 + n * .7, 0, 1), 0, 3)].copy()
    m = fbm(g, size, 2, 3)
    moss = m > .66
    mt = np.clip((m - .66) * 7, 0, 1)
    mi = _dither(.05 + mt * .75, 0, 3)
    alb[moss] = MOSS_F[mi][moss]
    for (x, y) in _poisson(g, size, 6.5):                                  # feuilles mortes, brindilles
        c = LITTER[int(g.integers(1, 4))]
        dw, dh = int(g.integers(2, 4)), int(g.integers(1, 3))
        for dy in range(dh):
            for dx in range(dw):
                alb[(y + dy) % size, (x + dx) % size] = c
    for (x, y) in _poisson(g, size, 11.0):                                 # petits cailloux
        alb[y % size, x % size] = (112, 108, 98)
        alb[y % size, (x + 1) % size] = (84, 82, 76)
    h = np.clip(n * .5 + mt * .4, 0, 1)
    return Channels(alb, h, np.full((size, size), 1.0), normal_strength=.9)


def leaf_litter(seed: int, size: int = 64) -> Channels:
    g = rng(seed, "leaf_litter")
    alb = np.zeros((size, size, 3), np.uint8)
    alb[:] = LITTER[0]
    h = np.zeros((size, size))
    for (x, y) in _poisson(g, size, 3.6):
        c = int(g.integers(1, 5))
        L = int(g.integers(3, 6))
        ang = g.uniform(0, np.pi)
        for s in range(L):
            for w in (0, 1):
                xx = int(x + np.cos(ang) * s + w * -np.sin(ang)) % size
                yy = int(y + np.sin(ang) * s + w * np.cos(ang)) % size
                alb[yy, xx] = (OLIVE[c % 3] if (x + y) % 7 == 0 else LITTER[min(4, c + (s == 1))])
                h[yy, xx] = .8
    n = fbm(g, size, 3, 2)
    dark = _bayer(size) < np.clip((.45 - n) * 4, 0, 1)
    alb[dark] = LITTER[0]
    return Channels(alb, h, np.full((size, size), 1.0), normal_strength=1.1)


def bark_v3(seed: int, size: int = 32) -> Channels:
    """Écorce en plaques verticales : colonnes de largeur variable, fissures sombres, cassures horizontales, lichen clairsemé."""
    g = rng(seed, "bark_v3")
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    x = 0
    while x < size:
        w = int(g.integers(3, 6))
        base = int(g.integers(2, 5))
        for xx in range(x, min(size, x + w)):
            u = (xx - x) / max(1, w - 1)
            for yy in range(size):
                tone = base + (1 if u < .35 else (-1 if u > .75 else 0)) + (1 if (yy // 6 + x) % 5 == 0 else 0)
                alb[yy, xx % size] = BARK3[int(np.clip(tone, 0, 5))]
                h[yy, xx % size] = .35 + .5 * (1 - abs(u - .4) * 1.6)
        for yy in range(size):                                              # fissure à droite de la plaque
            if g.random() < .85:
                alb[yy, (x + w - 1) % size] = BARK3[0]
                h[yy, (x + w - 1) % size] = 0
        x += w
    for _ in range(5):                                                      # cassures horizontales
        y0, x0, L = int(g.integers(0, size)), int(g.integers(0, size)), int(g.integers(3, 7))
        for k in range(L):
            alb[y0, (x0 + k) % size] = BARK3[0]
            h[y0, (x0 + k) % size] = 0
    lich = fbm(g, size, 2, 3) > .62
    alb[lich & (_bayer(size) < .55)] = (112, 140, 96)
    return Channels(alb, h, np.full((size, size), .95), normal_strength=2.2)


def birch_bark(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "birch_bark")
    n = fbm(g, size, 3, 2)
    alb = BIRCH3[_dither(np.clip(.55 + n * .45, 0, 1), 2, 4)].copy()
    h = np.full((size, size), .6)
    for _ in range(7):
        y0, x0, L = int(g.integers(0, size)), int(g.integers(0, size)), int(g.integers(2, 6))
        th = 1
        for k in range(L):
            for t in range(th):
                alb[(y0 + t) % size, (x0 + k) % size] = BIRCH3[0]
                h[(y0 + t) % size, (x0 + k) % size] = 0
    return Channels(alb, h, np.full((size, size), .9), normal_strength=1.2)


REGISTRY["moss_floor"] = (moss_floor, 64, "sol de sous-bois moussu")
REGISTRY["leaf_litter"] = (leaf_litter, 64, "litière de feuilles")
REGISTRY["bark"] = (bark_v3, 32, "écorce en plaques")
REGISTRY["birch_bark"] = (birch_bark, 32, "écorce de bouleau")

from . import cyberpunk  # noqa: E402,F401  (enregistre les textures du biome cyberpunk)
