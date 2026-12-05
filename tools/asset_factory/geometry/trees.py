"""Arbres par grammaire botanique : L-système paramétrique stochastique à bourgeons.

Chaque espèce est un jeu de règles par ordre de ramification (0 = tronc, 1 = charpentières, 2 = rameaux…) :
  - un bourgeon apical prolonge l'axe (internœuds de longueur décroissante, bruit de direction, tropismes : phototropisme +Y, gravitropisme −Y) ;
  - à chaque nœud, des bourgeons latéraux naissent selon une probabilité fonction de la position le long de l'axe, par verticilles
    (phyllotaxie : angle divergent 137,5°) avec un angle d'insertion propre à l'ordre et une vigueur réduite (dominance apicale) ;
  - les rayons suivent le modèle du tuyau (Leonardo / Shinozaki) : r_parent^e = Σ r_enfants^e, ce qui donne des jonctions cohérentes ;
  - les extrémités sont effilées (pas de coupe plate) ; les enfants naissent à l'intérieur du parent avec un collet évasé ;
  - les racines sont des axes de même grammaire, gravitropes, qui plongent dans le sol ; l'empattement est un renflement lobé à la base.
Le feuillage n'est pas modélisé : le JSON voisin liste des ancres (position, rayon de l'amas, type, ordre) que le moteur garnit de sprites."""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np
import trimesh
from trimesh.visual import TextureVisuals

from ..core import ASSETS, register, rng

GOLDEN = np.radians(137.5)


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


# ---------------------------------------------------------------------------------------------------------------- grammaire

@dataclass
class Rule:
    """Règle d'un ordre de ramification."""
    n: tuple[int, int]            # nombre d'internœuds (min, max) pour une vigueur de 1
    length: float                 # longueur d'un internœud
    wobble: float                 # écart de direction par internœud (rad)
    tropism: float                # + = phototropisme, − = gravitropisme (par internœud, croît vers l'apex)
    droop: float = 0.0            # gravitropisme supplémentaire croissant vers l'apex (retombée)
    branch_from: float = 0.3      # fraction de l'axe avant laquelle il n'y a pas de latérales
    branch_prob: float = 0.8
    whorl: int = 1                # latérales par nœud
    angle: tuple[float, float] = (45.0, 65.0)   # angle d'insertion (degrés)
    vigor: float = 0.65           # vigueur des enfants relativement au parent
    taper_to: float = 1.0         # le dernier tiers de l'axe est raccourci pour une fin pointue (silhouette)


@dataclass
class Species:
    name: str
    rules: list[Rule]
    r_end: float                  # rayon des extrémités
    root_count: int = 5
    root_len: float = 1.6
    leaf_kind: str = "broad"
    leaf_r: float = 1.5           # rayon d'un amas de feuillage
    leaf_orders: tuple[int, ...] = (2,)
    leaf_prob_mid: float = 0.25   # probabilité d'une ancre intermédiaire sur un rameau terminal
    leafless: bool = False
    buttress: float = 0.55        # amplitude du renflement lobé à la base
    lean: float = 0.0
    flare_h: float = 0.9


SPECIES: dict[str, Species] = {
    "oak": Species("oak", [
        Rule((6, 7), .55, .20, .06, 0.0, .30, .9, 2, (48, 66), .62),
        Rule((4, 6), .52, .30, .07, .06, .15, .65, 1, (40, 70), .66),
        Rule((3, 4), .40, .34, .02, .10, .2, .6, 1, (35, 60), .7),
        Rule((2, 3), .32, .35, -.02, .14, 1.0, 0, 1, (30, 50), .8),
    ], r_end=.050, leaf_r=1.55, leaf_orders=(2, 3)),
    "beech": Species("beech", [
        Rule((13, 15), .55, .07, .10, 0.0, .45, .85, 2, (62, 82), .55),
        Rule((3, 5), .50, .22, .03, .16, .2, .6, 1, (42, 65), .62),
        Rule((2, 3), .38, .30, -.02, .24, 1.0, 0, 1, (35, 55), .8),
    ], r_end=.038, leaf_r=1.35, leaf_orders=(1, 2), root_count=5, buttress=.45),
    "birch": Species("birch", [
        Rule((11, 13), .55, .14, .05, 0.0, .5, .85, 1, (28, 48), .5),
        Rule((3, 4), .45, .24, .0, .38, .2, .6, 1, (30, 50), .6),
        Rule((2, 3), .34, .30, -.03, .48, 1.0, 0, 1, (30, 50), .8),
    ], r_end=.028, leaf_kind="light", leaf_r=1.05, leaf_orders=(1, 2), root_count=3, root_len=.7, buttress=.25),
    "pine": Species("pine", [
        Rule((19, 22), .50, .05, .08, 0.0, .28, .8, 2, (78, 95), .5),
        Rule((3, 5), .46, .14, .0, .32, .1, .7, 1, (55, 80), .62),
        Rule((2, 3), .36, .22, -.02, .22, 1.0, 0, 1, (40, 60), .8),
    ], r_end=.034, leaf_kind="conifer", leaf_r=1.35, leaf_orders=(1,), leaf_prob_mid=0.0, buttress=.4),
    "twisted": Species("twisted", [
        Rule((6, 7), .46, .60, .04, 0.0, .35, .85, 1, (50, 80), .68),
        Rule((4, 5), .50, .52, .0, .10, .1, .7, 1, (40, 70), .66),
        Rule((3, 4), .40, .42, -.02, .12, .2, .55, 1, (30, 60), .7),
        Rule((2, 3), .32, .40, -.02, .16, 1.0, 0, 1, (30, 50), .8),
    ], r_end=.048, leaf_r=1.4, leaf_orders=(2, 3), buttress=.7, root_count=6, root_len=2.0, lean=.35),
    "dead": Species("dead", [
        Rule((9, 10), .5, .16, .02, .02, .35, .85, 2, (45, 85), .6),
        Rule((5, 6), .45, .32, .02, .06, .1, .8, 1, (40, 80), .65),
        Rule((3, 4), .38, .40, .0, .10, .1, .7, 1, (35, 70), .65),
        Rule((2, 3), .3, .42, .0, .10, 1.0, 0, 1, (30, 60), .8),
    ], r_end=.035, leafless=True, buttress=.4),
}
SPECIES["giant"] = SPECIES["oak"]


@dataclass
class Branch:
    pts: list
    order: int
    children: list = field(default_factory=list)       # (index, Branch)
    radii: list = field(default_factory=list)
    is_root: bool = False


def _perp(d: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    ref = np.array([0, 1.0, 0]) if abs(d[1]) < .9 else np.array([1.0, 0, 0])
    u = np.cross(d, ref)
    u /= np.linalg.norm(u)
    return u, np.cross(d, u)


def _rotate(v: np.ndarray, axis: np.ndarray, ang: float) -> np.ndarray:
    axis = axis / (np.linalg.norm(axis) + 1e-12)
    return v * np.cos(ang) + np.cross(axis, v) * np.sin(ang) + axis * np.dot(axis, v) * (1 - np.cos(ang))


def _grow(g, sp: Species, start, d0, order: int, vigor: float, phi0: float, scale: float = 1.0) -> Branch:
    rule = sp.rules[min(order, len(sp.rules) - 1)]
    n = max(2, int(round(g.uniform(*rule.n) * vigor)))
    d = np.asarray(d0, float) / np.linalg.norm(d0)
    p = np.asarray(start, float)
    pts = [p.copy()]
    b = Branch(pts, order)
    phi = phi0
    lean_axis = np.array([np.cos(phi0), 0, np.sin(phi0)])
    for i in range(n):
        t = (i + 1) / n
        u, v = _perp(d)
        a = g.normal(0, rule.wobble)
        d = _rotate(d, np.cos(g.uniform(0, 6.283)) * u + np.sin(g.uniform(0, 6.283)) * v, a)
        d = d + np.array([0, rule.tropism - rule.droop * t * t * 3.0, 0])
        if order == 0:
            d = d + lean_axis * sp.lean * .25
        d /= np.linalg.norm(d)
        step = rule.length * scale * (1.0 - .35 * t * rule.taper_to) * g.uniform(.9, 1.1)
        p = p + d * step
        pts.append(p.copy())
        if order < len(sp.rules) - 1 and t >= rule.branch_from and g.random() < rule.branch_prob * (1 - .25 * t):
            for k in range(rule.whorl):
                phi += GOLDEN if rule.whorl == 1 else 2 * np.pi / rule.whorl
                u2, v2 = _perp(d)
                axis = np.cos(phi) * u2 + np.sin(phi) * v2
                ang = np.radians(g.uniform(*rule.angle))
                cd = d * np.cos(ang) + axis * np.sin(ang)
                child = _grow(g, sp, p, cd, order + 1, min(1.1, vigor * (.55 + .5 * rule.vigor) * g.uniform(.85, 1.15)), phi, scale)
                b.children.append((len(pts) - 1, child))
    return b


def _grow_root(g, start, d0, length: float, order: int = 0) -> Branch:
    d = np.asarray(d0, float) / np.linalg.norm(d0)
    p = np.asarray(start, float)
    pts = [p.copy()]
    b = Branch(pts, order, is_root=True)
    n = max(3, int(length / .32))
    for i in range(n):
        t = (i + 1) / n
        d = d + np.array([g.normal(0, .18), -.16 - .5 * t, g.normal(0, .18)])
        d /= np.linalg.norm(d)
        p = p + d * .32 * (1 - .4 * t)
        pts.append(p.copy())
        if p[1] < -.3:
            break
        if order == 0 and i == n // 2 and g.random() < .8:
            ang = g.uniform(0, 6.28)
            side = np.array([np.cos(ang), -.1, np.sin(ang)])
            b.children.append((len(pts) - 1, _grow_root(g, p, side + d, length * .55, 1)))
    return b


def _radii(b: Branch, r_end: float, e: float = 2.4) -> None:
    for _, c in b.children:
        _radii(c, r_end * (.8 if b.is_root else 1.0), e)
    n = len(b.pts)
    r = [0.0] * n
    acc = r_end ** e
    kids: dict[int, float] = {}
    for idx, c in b.children:
        kids[idx] = kids.get(idx, 0.0) + c.radii[0] ** e
    r[n - 1] = (acc + kids.get(n - 1, 0.0)) ** (1 / e)
    for j in range(n - 2, -1, -1):
        acc = r[j + 1] ** e + kids.get(j, 0.0)
        r[j] = max(acc ** (1 / e), r[j + 1] * 1.045)           # léger défilement même sans ramification
    b.radii = r


def _catmull(pts: np.ndarray, radii: np.ndarray, sub: int) -> tuple[np.ndarray, np.ndarray]:
    n = len(pts)
    P = np.vstack([pts[0] * 2 - pts[1], pts, pts[-1] * 2 - pts[-2]])
    out, rr = [], []
    for i in range(n - 1):
        p0, p1, p2, p3 = P[i], P[i + 1], P[i + 2], P[i + 3]
        for s in range(sub):
            t = s / sub
            out.append(.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (-p0 + 3 * p1 - 3 * p2 + p3) * t ** 3))
            rr.append(radii[i] * (1 - t) + radii[i + 1] * t)
    out.append(pts[-1])
    rr.append(radii[-1])
    return np.array(out), np.array(rr)


def _tube(acc: _Acc, g, pts: np.ndarray, radii: np.ndarray, sides: int, wobble: float, lobes: tuple[float, float, float] | None = None,
          flare_start: float = 0.0, taper_tip: bool = True) -> None:
    n = len(pts)
    t = np.gradient(pts, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True) + 1e-9
    ref = np.array([0, 0, 1.0]) if abs(t[0][2]) < .9 else np.array([1.0, 0, 0])
    nrm = np.cross(np.cross(t[0], ref), t[0])
    nrm /= np.linalg.norm(nrm)
    base = len(acc.v)
    length = 0.0
    ph = g.uniform(0, 6.28, 3)
    radii = radii.copy()
    if taper_tip:                                         # extrémité effilée : jamais de coupe plate
        radii[-1] = max(radii[-1] * .15, .004)
        if n > 2:
            radii[-2] = radii[-2] * .7
    for i in range(n):
        if i:
            length += float(np.linalg.norm(pts[i] - pts[i - 1]))
            nrm = nrm - np.dot(nrm, t[i]) * t[i]
            nrm /= np.linalg.norm(nrm) + 1e-9
        b = np.cross(t[i], nrm)
        rr = radii[i]
        if flare_start and i < 3:                         # collet à la naissance d'une branche
            rr *= 1 + flare_start * (1 - i / 3) ** 2
        for k in range(sides + 1):
            a = 2 * np.pi * k / sides
            w = 1 + wobble * (np.sin(a * 2 + ph[0] + i * .9) * .6 + np.sin(a * 3 + ph[1] - i * 1.3) * .4)
            if lobes is not None:                         # renflement lobé : racines contreforts
                amp, kk, h = lobes
                w *= 1 + amp * max(0.0, np.cos(kk * a + ph[2])) ** 2 * np.exp(-pts[i][1] / h)
            d = np.cos(a) * nrm + np.sin(a) * b
            acc.v.append(pts[i] + d * rr * w)
            acc.n.append(d)
            acc.uv.append((a / (2 * np.pi) * 2 * np.pi * max(radii[0], .15), length))
    for i in range(n - 1):
        for k in range(sides):
            a0 = base + i * (sides + 1) + k
            b0 = a0 + sides + 1
            acc.f.append((a0, a0 + 1, b0))
            acc.f.append((a0 + 1, b0 + 1, b0))


def _emit(acc: _Acc, g, b: Branch, sp: Species, tips: list, scale: float, trunk: bool) -> None:
    pts = np.array(b.pts)
    r = np.array(b.radii)
    sub = 3 if r[0] > .2 else 2
    P, R = _catmull(pts, r, sub)
    sides = 10 if r[0] > .25 else (7 if r[0] > .08 else 5)
    lobes = (sp.buttress, int(g.integers(4, 7)), sp.flare_h) if (trunk and b.order == 0 and not b.is_root) else None
    _tube(acc, g, P, R, sides, .10 if r[0] > .08 else .05, lobes, flare_start=0.0 if (trunk or b.is_root) else .38)
    if not sp.leafless and not b.is_root:
        terminal = not b.children
        if b.order in sp.leaf_orders and terminal:
            tips.append({"p": [round(float(x), 3) for x in pts[-1]], "r": round(sp.leaf_r * g.uniform(.85, 1.15) * (.9 + .1 * b.order), 3), "k": sp.leaf_kind, "o": b.order})
            if len(pts) > 3 and g.random() < sp.leaf_prob_mid:
                m = pts[len(pts) // 2]
                tips.append({"p": [round(float(x), 3) for x in m], "r": round(sp.leaf_r * .75, 3), "k": sp.leaf_kind, "o": b.order})
    for _, c in b.children:
        _emit(acc, g, c, sp, tips, scale, False)


def grow_tree(seed: int, kind: str) -> tuple[trimesh.Trimesh, dict]:
    g = rng(seed, "lsys", kind)
    sp = SPECIES[kind]
    scale = 1.55 if kind == "giant" else 1.0
    tilt = np.array([g.uniform(-.06, .06) + sp.lean * g.choice([-1, 1]) * .5, 1.0, g.uniform(-.06, .06)])
    trunk = _grow(g, sp, [0, 0, 0], tilt, 0, 1.0, g.uniform(0, 6.28), scale)
    _radii(trunk, sp.r_end * scale)
    acc = _Acc()
    tips: list = []
    _emit(acc, g, trunk, sp, tips, scale, True)
    r0 = trunk.radii[0]
    for k in range(sp.root_count):                        # racines apparentes
        a = 2 * np.pi * k / sp.root_count + g.uniform(-.35, .35)
        start = np.array([np.cos(a) * r0 * .5, r0 * .55, np.sin(a) * r0 * .5])
        root = _grow_root(g, start, [np.cos(a), -.25, np.sin(a)], sp.root_len * scale * g.uniform(.8, 1.3))
        _radii(root, .045 * scale)
        root.radii = [max(x, 0.03) for x in root.radii]
        _emit(acc, g, root, sp, tips, scale, False)
    m = acc.mesh()
    return m, {"kind": kind, "tips": tips, "height": float(m.vertices[:, 1].max()), "trunk_r": float(r0)}


def _log_tube(g, ln: float, r: float) -> trimesh.Trimesh:
    acc = _Acc()
    pts = np.array([[x, r * .85 + .04 * np.sin(x * 2), np.sin(x * 1.3) * .06] for x in np.linspace(-ln / 2, ln / 2, 9)])
    _tube(acc, g, pts, np.linspace(r, r * .75, 9), 9, .10, taper_tip=False)
    # souche relevée et racines à un bout
    root_acc = acc
    for k in range(4):
        a = k * 1.6 + g.uniform(-.3, .3)
        _tube(root_acc, g, np.array([[-ln / 2 + .1, r * .8, 0], [-ln / 2 - .35, r * .5, np.sin(a) * .45], [-ln / 2 - .6, .05, np.sin(a) * .8]]),
              np.array([r * .4, r * .22, .05]), 6, .12)
    return root_acc.mesh()


def log(seed: int, name: str = "log") -> Path:
    g = rng(seed, "log")
    return _export_tree(name, _log_tube(g, g.uniform(2.6, 4.0), .3), seed, {"kind": "log", "tips": []})


def stump(seed: int, name: str = "stump") -> Path:
    g = rng(seed, "stump3")
    acc = _Acc()
    pts = np.array([[0, y, 0] for y in np.linspace(0, .7, 6)])
    _tube(acc, g, pts, np.array([.5, .38, .33, .3, .3, .28]), 9, .2, lobes=(.5, 5, .4), taper_tip=False)
    for k in range(5):
        a = 2 * np.pi * k / 5 + g.uniform(-.3, .3)
        _tube(acc, g, np.array([[np.cos(a) * .3, .25, np.sin(a) * .3], [np.cos(a) * .7, .1, np.sin(a) * .7], [np.cos(a) * 1.1, -.05, np.sin(a) * 1.1]]),
              np.array([.16, .09, .04]), 6, .12)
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
