"""Générateurs de textures pixel art répétables. Chaque générateur renvoie les canaux d'un matériau à la résolution réelle
(16, 32, 64 ou 128 px) : albedo (couleurs de palette, jamais interpolées), height (analytique, pas une conversion de gris),
roughness, et éventuellement emission / metallic."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable

import numpy as np

from ..core import apply_ramp, fbm, ramp, rng

GRASS = ramp("#1e4a2c", "#2c6a36", "#3d8a3e", "#58a548", "#7cc060", "#a3d97a")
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


def grass(seed: int, size: int = 32, flowers: bool = False, dry: bool = False) -> Channels:
    g = rng(seed, "grass", str(flowers), str(dry))
    pal = GRASS_DRY if dry else GRASS
    n = fbm(g, size, 3, 3)
    t = np.clip(.12 + .62 * n + .08 * g.random((size, size)), 0, .999)
    alb = apply_ramp(t, pal).copy()
    h = n * .5
    for _ in range(size * size // 26):                     # brins : petits traits verticaux plus clairs au sommet
        x, y, ln = int(g.integers(size)), int(g.integers(size)), int(g.integers(2, 4))
        base = int(np.clip(t[y, x] * len(pal), 0, len(pal) - 1))
        for k in range(ln):
            _wrap_set(alb, x, y - k, pal[min(len(pal) - 1, base + 1 + (k == ln - 1))])
            h[(y - k) % size, x % size] = min(1.0, h[(y - k) % size, x % size] + .3)
    if flowers:
        for col in ((250, 250, 240), (250, 214, 84), (236, 138, 176), (250, 250, 240)):
            x, y = int(g.integers(2, size - 2)), int(g.integers(2, size - 2))
            _wrap_set(alb, x, y, col)
            _wrap_set(alb, x, y + 1, GRASS[1])
            h[y, x] = .9
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .95), normal_strength=1.4)


def dirt(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "dirt")
    n = fbm(g, size, 4, 3)
    t = np.clip(.15 + .7 * n + .1 * (g.random((size, size)) - .5), 0, .999)
    alb = apply_ramp(t, DIRT).copy()
    h = n.copy()
    for _ in range(size * size // 40):                     # cailloux : ellipses de 2x1 à 3x2
        x, y, w = int(g.integers(size)), int(g.integers(size)), int(g.integers(2, 4))
        for dx in range(w):
            for dy in range(2 if w > 2 else 1):
                _wrap_set(alb, x + dx, y + dy, DIRT[4] if dy == 0 else DIRT[1])
                h[(y + dy) % size, (x + dx) % size] = .95 if dy == 0 else .7
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .9), normal_strength=2.2)


def sand(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "sand")
    n = fbm(g, size, 3, 3)
    yy = np.arange(size)[:, None] / size
    t = np.clip(.5 + .28 * np.sin(2 * np.pi * (yy * 3 + n * .7)) + .3 * (n - .5), 0, .999)   # rides de sable
    alb = apply_ramp(t, SAND)
    for _ in range(size * size // 60):
        x, y = int(g.integers(size)), int(g.integers(size))
        _wrap_set(alb, x, y, SAND[0])
    return Channels(alb, t, np.full((size, size), .88), normal_strength=1.6)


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


def cobble(seed: int, size: int = 32, cells: int = 5) -> Channels:
    g = rng(seed, "cobble", str(size))
    d1, d2, ident, ox, oy = _voronoi(g, size, cells)
    tone = g.random(cells * cells)[ident]
    lit = np.clip(.3 + .45 * tone - .22 * np.clip(oy / (size / cells / 2), -1, 1) - .12 * np.clip(ox / (size / cells / 2), -1, 1), 0, .999)
    alb = apply_ramp(lit, STONE).copy()
    edge = d2 - d1
    alb[edge < 1.5] = MORTAR
    h = np.clip(edge / 4.0, 0, 1)
    rough = np.where(edge < 1.5, 1.0, .75)
    return Channels(alb, h, rough, normal_strength=3.0)


def cliff(seed: int, size: int = 32) -> Channels:
    g = rng(seed, "cliff")
    n = fbm(g, size, 3, 3)
    yy = np.arange(size)[:, None] / size
    t = np.clip(.5 + .22 * np.sin(2 * np.pi * (yy * 4 + n * .9)) + .35 * (n - .5), 0, .999)   # strates horizontales
    alb = apply_ramp(t, CLIFF).copy()
    h = t.copy()
    for _ in range(size // 6):                             # fissures : marches aléatoires sombres
        x, y = int(g.integers(size)), int(g.integers(size))
        for _ in range(int(g.integers(3, 8))):
            _wrap_set(alb, x, y, CLIFF[0])
            h[y % size, x % size] = 0
            x += int(g.integers(-1, 2))
            y += 1
    return Channels(alb, h, np.full((size, size), .92), normal_strength=2.6)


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
    "grass": (grass, 32, "herbe"),
    "grass_flowers": (lambda seed, size=32: grass(seed, size, flowers=True), 32, "herbe fleurie"),
    "grass_dry": (lambda seed, size=32: grass(seed, size, dry=True), 32, "herbe sèche"),
    "dirt": (dirt, 32, "terre"),
    "sand": (sand, 32, "sable"),
    "cobble": (cobble, 32, "pavés"),
    "cliff": (cliff, 32, "falaise rocheuse"),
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
for _n in ("grass", "grass_flowers", "grass_dry", "dirt", "sand"):          # 64 px = 2 unités : moins de répétition visible
    _f, _s, _d = REGISTRY[_n]
    REGISTRY[_n] = (_f, 64, _d)
