"""Textures du biome cyberpunk : palette industrielle (béton gris, asphalte, métal), sans rose ni bleu de convention.
Les lumières colorées (sodium, turquoise) viennent de l'éclairage, pas de l'albédo : ces matériaux restent neutres."""
from __future__ import annotations

import numpy as np

from ..core import apply_ramp, fbm, ramp, rng
from .generators import REGISTRY, Channels

ASPHALT = ramp("#14161a", "#1c1f24", "#262a30", "#32363c", "#42464c", "#585c60")
CONCRETE = ramp("#2c2e30", "#3e4042", "#54575a", "#6c6f70", "#868887", "#a0a29e")
SIDEWALK = ramp("#34363a", "#484b4e", "#5e6164", "#767a7a", "#909492")
METAL = ramp("#16191c", "#23282c", "#323a40", "#46515a", "#5e6b74", "#7c8a92")
RUST = ramp("#3a2216", "#5a3420", "#7a4a2a")
GRIME = (18, 20, 22)


def _speckle(g: np.random.Generator, size: int, n: int) -> list[tuple[int, int]]:
    return [(int(g.integers(size)), int(g.integers(size))) for _ in range(n)]


def asphalt(seed: int, size: int = 64) -> Channels:
    """Bitume : grain fin, plaques de réparation légèrement plus claires, fissures sombres et gravillons."""
    g = rng(seed, "asphalt")
    low = fbm(g, size, 4, 3)
    fine = g.random((size, size))
    t = np.clip(.18 + .55 * low + .22 * (fine - .5), 0, .999)
    alb = apply_ramp(t, ASPHALT)
    h = .4 * low + .15 * fine
    for _ in range(3):                                   # fissures : marche aléatoire orientée
        x, y = int(g.integers(size)), int(g.integers(size))
        a = float(g.random()) * 6.28
        for _s in range(int(g.integers(14, 30))):
            alb[y % size, x % size] = GRIME
            h[y % size, x % size] = 0
            a += float(g.normal(0, .5))
            x += int(round(np.cos(a)))
            y += int(round(np.sin(a)))
    for (x, y) in _speckle(g, size, size // 3):          # gravillons clairs
        alb[y, x] = ASPHALT[5]
        h[y, x] = 1
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .6) - .15 * low, normal_strength=1.6)


def sidewalk(seed: int, size: int = 32) -> Channels:
    """Dalles de béton de 16 px (0,5 unité) : joints, taches d'humidité, éclats aux angles."""
    g = rng(seed, "sidewalk")
    low = fbm(g, size, 3, 2)
    alb = apply_ramp(np.clip(.2 + .6 * low + .15 * (g.random((size, size)) - .5), 0, .999), SIDEWALK)
    h = .5 + .3 * low
    cell = 16
    for i in range(size):
        for k in (0, cell):
            alb[i, k % size] = ramp("#16181a")[0]
            alb[k % size, i] = ramp("#16181a")[0]
            h[i, k % size] = 0
            h[k % size, i] = 0
    for (x, y) in _speckle(g, size, 10):
        alb[y, x] = SIDEWALK[0]
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .7), normal_strength=2.0)


def concrete(seed: int, size: int = 32) -> Channels:
    """Béton banché : joints de coffrage, trous de tirant, coulures verticales sombres."""
    g = rng(seed, "concrete")
    low = fbm(g, size, 3, 3)
    streak = fbm(g, size, 2, 2)
    streak = np.tile(streak.mean(axis=0, keepdims=True), (size, 1))        # coulures : le bruit ne varie qu'en x
    t = np.clip(.45 + .5 * (low - .5) - .35 * (streak - .5) + .12 * (g.random((size, size)) - .5), 0, .999)
    alb = apply_ramp(t, CONCRETE)
    h = .5 + .3 * low
    for y in (0, size // 2):                             # joints horizontaux
        alb[y, :] = CONCRETE[0]
        h[y, :] = 0
    alb[:, 0] = CONCRETE[1]
    for (x, y) in ((size // 4, size // 4), (3 * size // 4, size // 4), (size // 4, 3 * size // 4), (3 * size // 4, 3 * size // 4)):
        alb[y, x] = CONCRETE[0]
        alb[y + 1, x] = CONCRETE[2]
        h[y, x] = 0
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .85), normal_strength=2.2)


def metal_plate(seed: int, size: int = 32) -> Channels:
    """Tôle nervurée : panneaux rivetés, traînées de rouille à la base, reflets en haut des nervures."""
    g = rng(seed, "metal_plate")
    low = fbm(g, size, 3, 2)
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    for y in range(size):
        for x in range(size):
            rib = (x % 8)
            v = .3 + .35 * low[y, x] + (.22 if rib == 1 else (-.18 if rib == 7 else 0.0))
            alb[y, x] = METAL[int(np.clip(v, 0, .999) * len(METAL))]
            h[y, x] = .9 if rib in (1, 2) else (.2 if rib == 7 else .55)
    rust = np.clip(fbm(g, size, 4, 3) - .55, 0, 1) * 3
    for y in range(size):
        for x in range(size):
            if rust[y, x] > .5:
                alb[y, x] = RUST[int(min(rust[y, x] - .5, .99) * 3)]
    for p in (0, size // 2):                              # rivets sur les joints de panneau
        for x in range(2, size, 8):
            alb[p, x] = METAL[5]
            alb[(p + 1) % size, x] = METAL[0]
    return Channels(alb, np.clip(h, 0, 1), np.full((size, size), .45) + .3 * (rust > .5), metallic=np.where(rust > .5, .1, .75).astype(float), normal_strength=2.6)


def grate(seed: int, size: int = 32) -> Channels:
    """Caillebotis : barres métalliques croisées, vide sombre dessous."""
    g = rng(seed, "grate")
    alb = np.zeros((size, size, 3), np.uint8)
    h = np.zeros((size, size))
    for y in range(size):
        for x in range(size):
            bar = (x % 8 < 2) or (y % 8 < 2)
            if bar:
                alb[y, x] = METAL[3 if (x % 8 == 0 or y % 8 == 0) else 2]
                h[y, x] = 1
            else:
                alb[y, x] = (6, 7, 8)
    wear = fbm(g, size, 4, 2)                                   # usure : rouille et ternissement par plaques (dépend de la graine)
    for y in range(size):
        for x in range(size):
            if h[y, x] > .5 and wear[y, x] > .56:
                alb[y, x] = RUST[int(min((wear[y, x] - .56) * 8, .99) * 3)]
    return Channels(alb, h, np.full((size, size), .4) + .35 * (wear > .56), metallic=np.where((h > .5) & (wear <= .56), .8, 0.0).astype(float), normal_strength=3.0)


REGISTRY["asphalt"] = (asphalt, 64, "bitume urbain")
REGISTRY["sidewalk"] = (sidewalk, 32, "dalles de trottoir")
REGISTRY["concrete"] = (concrete, 32, "béton banché")
REGISTRY["metal_plate"] = (metal_plate, 32, "tôle nervurée")
REGISTRY["grate"] = (grate, 32, "caillebotis")
