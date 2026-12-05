"""Troncs, branches et racines en géométrie 3D (tubes à section irrégulière, ombrage lisse, UV en unités du monde).
Le feuillage n'est PAS modélisé ici : chaque arbre écrit à côté de son GLB un JSON `<nom>.json` listant les « pointes » (extrémités
de branches, avec rayon d'amas et type) sur lesquelles le moteur pose les sprites de feuillage multicouches."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
import trimesh
from trimesh.visual import TextureVisuals

from ..core import ASSETS, register, rng


class _Acc:
    def __init__(self) -> None:
        self.v: list = []
        self.n: list = []
        self.uv: list = []
        self.f: list = []

    def mesh(self) -> trimesh.Trimesh:
        m = trimesh.Trimesh(np.array(self.v), np.array(self.f), process=False)
        m.visual = TextureVisuals(uv=np.array(self.uv))
        m.vertex_normals = np.array(self.n)
        return m


def _tube(acc: _Acc, g, pts: np.ndarray, radii: np.ndarray, sides: int = 8, wobble: float = .14, flare: np.ndarray | None = None) -> None:
    """Tube le long d'une polyligne. wobble : irrégularité radiale ; flare : multiplicateurs de rayon par angle (racines, empattements)."""
    n = len(pts)
    t = np.gradient(pts, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True) + 1e-9
    ref = np.array([0, 0, 1.0]) if abs(t[0][2]) < .9 else np.array([1.0, 0, 0])
    nrm = np.cross(np.cross(t[0], ref), t[0])
    nrm /= np.linalg.norm(nrm)
    base = len(acc.v)
    length = 0.0
    seed_phase = g.uniform(0, 6.28, 3)
    for i in range(n):
        if i:
            length += float(np.linalg.norm(pts[i] - pts[i - 1]))
            nrm = nrm - np.dot(nrm, t[i]) * t[i]                      # transport parallèle
            nrm /= np.linalg.norm(nrm) + 1e-9
        b = np.cross(t[i], nrm)
        for k in range(sides + 1):
            a = 2 * np.pi * k / sides
            w = 1 + wobble * (np.sin(a * 2 + seed_phase[0] + i * .9) * .6 + np.sin(a * 3 + seed_phase[1] - i * 1.3) * .4)
            if flare is not None:
                w *= flare[i](a) if callable(flare[i]) else 1.0
            d = np.cos(a) * nrm + np.sin(a) * b
            acc.v.append(pts[i] + d * radii[i] * w)
            acc.n.append(d)
            acc.uv.append((a / (2 * np.pi) * 2 * np.pi * max(radii[0], .15) * 1.0, length))
    for i in range(n - 1):
        for k in range(sides):
            a0 = base + i * (sides + 1) + k
            a1 = a0 + 1
            b0 = a0 + sides + 1
            b1 = b0 + 1
            acc.f.append((a0, a1, b0))
            acc.f.append((a1, b1, b0))


def _curve(p0, p1, bend: np.ndarray, steps: int = 7) -> np.ndarray:
    t = np.linspace(0, 1, steps)[:, None]
    return (1 - t) * np.asarray(p0) + t * np.asarray(p1) + np.sin(t * np.pi) * bend


def _limb(acc: _Acc, g, tips: list, start, direction, length: float, r0: float, depth: int, leaf_r: float, kind: str, droop: float = 0.0) -> None:
    """Branche récursive : courbe, se divise en deux, se termine en pointe de feuillage."""
    d = np.asarray(direction, float)
    d /= np.linalg.norm(d)
    side = np.cross(d, [0, 1, 0])
    side /= np.linalg.norm(side) + 1e-9
    end = np.asarray(start) + d * length + np.array([0, -droop * length * .35, 0])
    pts = _curve(start, end, side * g.uniform(-.25, .25) * length + np.array([0, g.uniform(.0, .2) * length, 0]))
    radii = np.linspace(r0, max(r0 * .38, .035), len(pts))
    _tube(acc, g, pts, radii, 6 if r0 < .2 else 7, .1)
    if depth <= 0:
        tips.append({"p": [round(float(x), 3) for x in end], "r": round(leaf_r * g.uniform(.85, 1.15), 3), "k": kind})
        return
    for s in (-1, 1):
        nd = d * .85 + side * s * g.uniform(.45, .85) + np.array([0, g.uniform(.0, .5), 0])
        ln = length * g.uniform(.55, .8)
        _limb(acc, g, tips, pts[-1] if g.random() < .5 else pts[-2], nd, ln, radii[-1] * .9, depth - 1, leaf_r * .85, kind, droop)
    if g.random() < .6:                                                    # prolongement
        _limb(acc, g, tips, pts[-1], d + np.array([0, .25, 0]), length * .55, radii[-1] * .8, depth - 1, leaf_r * .8, kind, droop)


def _roots(acc: _Acc, g, r: float, count: int, spread: float) -> None:
    for k in range(count):
        a = 2 * np.pi * k / count + g.uniform(-.3, .3)
        d = np.array([np.cos(a), 0, np.sin(a)])
        ln = spread * g.uniform(.8, 1.4)
        pts = []
        for s in np.linspace(0, 1, 6):
            pts.append(d * (r * .35 + ln * s) + [0, r * .9 * (1 - s) ** 1.8 - .12 * s + (.1 * np.sin(s * 6 + k)), 0])
        pts = np.array(pts)
        rad = np.linspace(r * .55, r * .08, 6)
        _tube(acc, g, pts, rad, 6, .18)


def _trunk(acc: _Acc, g, height: float, r0: float, r1: float, lean: float, sway: float, steps: int = 12) -> np.ndarray:
    pts = []
    ph = g.uniform(0, 6.28)
    for i in range(steps + 1):
        t = i / steps
        pts.append([np.sin(t * 3.2 + ph) * sway + lean * t * t * height, t * height, np.cos(t * 2.6 + ph * .7) * sway * .8])
    pts = np.array(pts)
    t = np.linspace(0, 1, steps + 1)
    radii = r1 + (r0 - r1) * (1 - t) ** 1.6 + r0 * .55 * np.exp(-t * 12)      # empattement à la base
    _tube(acc, g, pts, radii, 10, .16)
    return pts


def grow_tree(seed: int, kind: str) -> tuple[trimesh.Trimesh, dict]:
    g = rng(seed, "tree3", kind)
    acc = _Acc()
    tips: list = []
    if kind in ("oak", "giant"):
        s = 1.55 if kind == "giant" else 1.0
        h = 4.2 * s * g.uniform(.9, 1.15)
        r0 = .62 * s
        pts = _trunk(acc, g, h, r0, r0 * .5, g.uniform(-.06, .06), .18 * s)
        _roots(acc, g, r0, 6, r0 * 2.2)
        top = pts[-1]
        for i in range(int(g.integers(3, 5))):
            a = 2 * np.pi * i / 4 + g.uniform(-.5, .5)
            _limb(acc, g, tips, top - [0, g.uniform(0, .8) * s, 0], [np.cos(a) * 1.3, g.uniform(.5, 1.0), np.sin(a) * 1.3], 2.6 * s, r0 * .42, 2, 1.7 * s, "broad")
        _limb(acc, g, tips, top, [g.uniform(-.3, .3), 1, g.uniform(-.3, .3)], 2.2 * s, r0 * .38, 2, 1.8 * s, "broad")
        # branche basse asymétrique
        a = g.uniform(0, 6.28)
        _limb(acc, g, tips, pts[6], [np.cos(a), .35, np.sin(a)], 3.0 * s, r0 * .3, 1, 1.5 * s, "broad", droop=.4)
    elif kind == "beech":
        h = 8.0 * g.uniform(.9, 1.15)
        pts = _trunk(acc, g, h, .42, .2, g.uniform(-.25, .25), .12)
        _roots(acc, g, .42, 5, .9)
        for i in range(int(g.integers(5, 7))):
            a = 2 * np.pi * i / 5 + g.uniform(-.5, .5)
            y = g.uniform(.5, .95)
            idx = min(len(pts) - 1, int(y * (len(pts) - 1)))
            _limb(acc, g, tips, pts[idx], [np.cos(a), g.uniform(.5, 1.1), np.sin(a)], g.uniform(1.4, 2.4), .13, 1, 1.45, "broad")
        tips.append({"p": [round(float(x), 3) for x in pts[-1]], "r": 1.7, "k": "broad"})
    elif kind == "birch":
        h = 7.0 * g.uniform(.9, 1.15)
        pts = _trunk(acc, g, h, .22, .1, g.uniform(-.3, .3), .22)
        _roots(acc, g, .22, 4, .5)
        for i in range(int(g.integers(5, 8))):
            a = g.uniform(0, 6.28)
            y = g.uniform(.45, .98)
            idx = min(len(pts) - 1, int(y * (len(pts) - 1)))
            _limb(acc, g, tips, pts[idx], [np.cos(a), g.uniform(.8, 1.6), np.sin(a)], g.uniform(.9, 1.7), .07, 1, 1.05, "light", droop=.2)
    elif kind == "pine":
        h = 10.5 * g.uniform(.9, 1.15)
        pts = _trunk(acc, g, h, .38, .12, g.uniform(-.15, .15), .1)
        _roots(acc, g, .38, 5, .8)
        for i in range(int(g.integers(9, 12))):
            y = .33 + .66 * i / 10
            idx = min(len(pts) - 1, int(y * (len(pts) - 1)))
            a = g.uniform(0, 6.28)
            L = 2.0 * (1.08 - y) + .5
            _limb(acc, g, tips, pts[idx], [np.cos(a), g.uniform(-.1, .25), np.sin(a)], L, .07, 0, 1.25 * (1.15 - y * .7), "conifer", droop=.6)
        tips.append({"p": [round(float(x), 3) for x in pts[-1]], "r": .9, "k": "conifer"})
    elif kind == "twisted":
        h = 3.6
        pts = _trunk(acc, g, h, .55, .28, g.uniform(.25, .45) * g.choice([-1, 1]), .45)
        _roots(acc, g, .55, 6, 1.8)
        top = pts[-1]
        a = g.uniform(0, 6.28)
        _limb(acc, g, tips, top, [np.cos(a) * 1.4, .6, np.sin(a) * 1.4], 3.4, .26, 2, 1.55, "broad", droop=.3)
        _limb(acc, g, tips, pts[7], [-np.cos(a), .5, -np.sin(a)], 2.4, .2, 1, 1.3, "broad", droop=.3)
    elif kind == "dead":
        h = 5.5
        pts = _trunk(acc, g, h, .36, .16, g.uniform(-.2, .2), .16)
        _roots(acc, g, .36, 5, .9)
        for i in range(int(g.integers(5, 7))):
            a = g.uniform(0, 6.28)
            idx = min(len(pts) - 1, int(g.uniform(.4, 1) * (len(pts) - 1)))
            _limb(acc, g, [], pts[idx], [np.cos(a), g.uniform(.4, 1.2), np.sin(a)], g.uniform(1.0, 2.2), .1, 2, 0, "none")
    else:
        raise ValueError(kind)
    m = acc.mesh()
    return m, {"kind": kind, "tips": tips, "height": float(m.vertices[:, 1].max())}


def log(seed: int, name: str = "log") -> Path:
    """Tronc couché : cylindre irrégulier, bout cassé, souche relevée."""
    g = rng(seed, "log")
    acc = _Acc()
    ln = g.uniform(2.6, 4.0)
    pts = np.array([[x, .26 + .05 * np.sin(x * 2), np.sin(x * 1.3) * .08] for x in np.linspace(-ln / 2, ln / 2, 9)])
    _tube(acc, g, pts, np.linspace(.3, .22, 9), 8, .12)
    _roots(acc, g, .3, 4, .5)
    return _export_tree(name, acc.mesh(), seed, {"kind": "log", "tips": []})


def stump(seed: int, name: str = "stump") -> Path:
    g = rng(seed, "stump3")
    acc = _Acc()
    pts = np.array([[0, y, 0] for y in np.linspace(0, .7, 6)])
    _tube(acc, g, pts, np.array([.5, .38, .33, .3, .3, .28]), 9, .2)
    _roots(acc, g, .5, 5, .8)
    return _export_tree(name, acc.mesh(), seed, {"kind": "stump", "tips": []})


def _export_tree(name: str, m: trimesh.Trimesh, seed: int, meta: dict) -> Path:
    scene = trimesh.Scene()
    scene.add_geometry(m, node_name="bark", geom_name="bark")
    out = ASSETS / "meshes" / f"{name}.glb"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(scene.export(file_type="glb"))
    side = out.with_suffix(".json")
    side.write_text(json.dumps(meta))
    register("mesh", name, [out, side], seed, {"kind": meta.get("kind")})
    return out


VARIANTS = {"oak": 3, "giant": 2, "beech": 3, "birch": 3, "pine": 3, "twisted": 2, "dead": 2}


def build_all(seed: int = 42) -> list[Path]:
    outs = []
    for kind, n in VARIANTS.items():
        for i in range(n):
            m, meta = grow_tree(seed + i * 17, kind)
            outs.append(_export_tree(f"tree_{kind}_{i}", m, seed + i, meta))
    outs += [log(seed + 1, "log_0"), log(seed + 2, "log_1"), stump(seed + 3, "stump_0")]
    return outs
