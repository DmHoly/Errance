"""Roches par fracture : sphère subdivisée déformée (fbm 3D), coupée par des plans de clivage (facettes planes d'orientations naturelles),
strates (ressauts réguliers selon une direction de litage), fissures (rainures étroites creusées) et base aplatie qui s'enfonce dans le sol.
Ombrage plat par facette ; la mousse et les fissures sombres sont ajoutées par le shader (normale vers le haut, creux)."""
from __future__ import annotations

from pathlib import Path

import numpy as np
import trimesh

from ..core import rng
from .builders import _export, _flat


def _noise3(g, pts: np.ndarray, freq: float, octaves: int = 3) -> np.ndarray:
    """Bruit de valeur 3D lissé : grille aléatoire interpolée trilinéairement."""
    grid = g.random((9, 9, 9))
    out = np.zeros(len(pts))
    amp, f, tot = 1.0, freq, 0.0
    for _ in range(octaves):
        p = (pts * f) % 8.0
        i = np.floor(p).astype(int)
        t = p - i
        t = t * t * (3 - 2 * t)
        v = 0.0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    w = (t[:, 0] if dx else 1 - t[:, 0]) * (t[:, 1] if dy else 1 - t[:, 1]) * (t[:, 2] if dz else 1 - t[:, 2])
                    v = v + w * grid[(i[:, 0] + dx) % 9, (i[:, 1] + dy) % 9, (i[:, 2] + dz) % 9]
        out += amp * v
        tot += amp
        amp *= .5
        f *= 2.1
    return out / tot


def rock_mesh(seed: int, size: float = 1.0, flat: float = .75, cuts: int = 6) -> trimesh.Trimesh:
    g = rng(seed, "rock2")
    m = trimesh.creation.icosphere(subdivisions=3, radius=1.0)
    v = m.vertices.copy()
    v *= (.75 + .5 * _noise3(g, v * 1.2 + 3, 1.0))[:, None]                      # masse irrégulière
    v *= np.array([g.uniform(.9, 1.4), flat, g.uniform(.8, 1.2)])
    bed = np.array([g.normal(0, .12), 1.0, g.normal(0, .12)])
    bed /= np.linalg.norm(bed)
    for _ in range(cuts):                                                       # plans de clivage
        n = g.normal(size=3)
        n[1] = abs(n[1]) * g.uniform(.2, 1.2)
        n /= np.linalg.norm(n)
        d = g.uniform(.45, .8)
        dist = v @ n - d
        v = np.where((dist > 0)[:, None], v - dist[:, None] * n[None, :], v)
    for _ in range(int(g.integers(1, 3))):                                      # fissures : rainure étroite
        n = g.normal(size=3)
        n /= np.linalg.norm(n)
        d = g.uniform(-.15, .3)
        w = g.uniform(.025, .045)
        dist = np.abs(v @ n - d)
        deep = np.clip(1 - dist / w, 0, 1)
        v = v - (deep * .10)[:, None] * (v / (np.linalg.norm(v, axis=1, keepdims=True) + 1e-9))
    h = v @ bed
    v = v + np.outer(.025 * np.sign(np.sin(h * 11.0)) * np.abs(np.sin(h * 11.0)) ** .5, bed)   # strates
    v[:, 1] = np.maximum(v[:, 1], -.18 * flat)                                   # base aplatie
    v *= size
    out = trimesh.Trimesh(v, m.faces, process=False)
    return out


def rock(seed: int, size: float = 1.0, name: str | None = None) -> Path:
    g = rng(seed, "rockset")
    parts = [rock_mesh(seed, size, flat=g.uniform(.55, .95), cuts=int(g.integers(5, 8)))]
    for k in range(int(g.integers(1, 3))):                                      # petits blocs au pied
        s = size * g.uniform(.28, .45)
        r = rock_mesh(seed * 7 + k, s, flat=.7, cuts=5)
        r.vertices = r.vertices + [g.uniform(-.8, .8) * size, 0.0, g.uniform(-.8, .8) * size]
        parts.append(r)
    return _export(name or f"rock_{seed}", {"rock": _flat(trimesh.util.concatenate(parts))}, seed, {"size": size})
