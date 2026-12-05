"""Générateurs de meshes simples exportés en GLB. Les UV sont exprimées en unités du monde (1 unité = PIXELS_PER_UNIT texels),
la mise à l'échelle de la texture se fait côté moteur grâce au champ world_size de material.json."""
from __future__ import annotations

from pathlib import Path

import numpy as np
import trimesh
from trimesh.visual import TextureVisuals

from ..core import ASSETS, register, rng


class MeshBuilder:
    """Accumule des quads et triangles avec sommets non partagés (ombrage plat) ; l'orientation est corrigée vers l'extérieur."""

    def __init__(self) -> None:
        self.v: list[np.ndarray] = []
        self.uv: list[tuple[float, float]] = []
        self.f: list[tuple[int, int, int]] = []

    def tri(self, p: list, uv: list, outward: np.ndarray) -> None:
        a, b, c = (np.asarray(x, float) for x in p)
        n = np.cross(b - a, c - a)
        order = (0, 1, 2) if np.dot(n, outward) >= 0 else (0, 2, 1)
        base = len(self.v)
        for i in range(3):
            self.v.append(np.asarray(p[i], float))
            self.uv.append(tuple(uv[i]))
        self.f.append((base + order[0], base + order[1], base + order[2]))

    def quad(self, p: list, uv: list, outward: np.ndarray) -> None:
        self.tri([p[0], p[1], p[2]], [uv[0], uv[1], uv[2]], outward)
        self.tri([p[0], p[2], p[3]], [uv[0], uv[2], uv[3]], outward)

    def mesh(self) -> trimesh.Trimesh:
        m = trimesh.Trimesh(np.array(self.v), np.array(self.f), process=False)
        m.visual = TextureVisuals(uv=np.array(self.uv))
        return m


def _box(b: MeshBuilder, lo, hi, uv_scale: float = 1.0, skip: tuple[str, ...] = ()) -> None:
    x0, y0, z0 = lo
    x1, y1, z1 = hi
    s = uv_scale
    faces = {
        "+x": ([(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)], [(z1, y0), (z0, y0), (z0, y1), (z1, y1)], (1, 0, 0)),
        "-x": ([(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], [(z0, y0), (z1, y0), (z1, y1), (z0, y1)], (-1, 0, 0)),
        "+z": ([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], [(x0, y0), (x1, y0), (x1, y1), (x0, y1)], (0, 0, 1)),
        "-z": ([(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], [(x1, y0), (x0, y0), (x0, y1), (x1, y1)], (0, 0, -1)),
        "+y": ([(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], [(x0, z1), (x1, z1), (x1, z0), (x0, z0)], (0, 1, 0)),
        "-y": ([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], [(x0, z0), (x1, z0), (x1, z1), (x0, z1)], (0, -1, 0)),
    }
    for k, (p, uv, n) in faces.items():
        if k not in skip:
            b.quad(p, [(u * s, 1 - v * s) for u, v in uv], np.array(n))


def _export(name: str, parts: dict[str, trimesh.Trimesh], seed: int, config: dict) -> Path:
    scene = trimesh.Scene()
    for k, m in parts.items():
        scene.add_geometry(m, node_name=k, geom_name=k)
    out = ASSETS / "meshes" / f"{name}.glb"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(scene.export(file_type="glb"))
    register("mesh", name, [out], seed, config)
    return out


def _extend(dst: MeshBuilder, src: MeshBuilder, yaw: float, offset) -> None:
    """Ajoute src à dst après rotation autour de Y (radians) et translation."""
    c, s_ = np.cos(yaw), np.sin(yaw)
    base = len(dst.v)
    for v in src.v:
        dst.v.append(np.array([v[0] * c + v[2] * s_, v[1], -v[0] * s_ + v[2] * c]) + np.asarray(offset))
    dst.uv.extend(src.uv)
    dst.f.extend((base + i, base + j, base + k) for i, j, k in src.f)


def _window(wood: MeshBuilder, glow: MeshBuilder, cx: float, cy: float, z: float, yaw: float, origin, ww: float = .62, wh: float = .66) -> None:
    """Fenêtre à croisillons : vitre émissive en retrait, cadre, appui, deux volets. Construite face à +z puis orientée."""
    wl, gl = MeshBuilder(), MeshBuilder()
    t = .07
    _box(gl, (cx - ww / 2, cy - wh / 2, z), (cx + ww / 2, cy + wh / 2, z + .03), 1.0, skip=("-z",))
    _box(wl, (cx - ww / 2 - t, cy + wh / 2, z), (cx + ww / 2 + t, cy + wh / 2 + t, z + .09), 1.0)
    _box(wl, (cx - ww / 2 - t, cy - wh / 2 - t, z), (cx + ww / 2 + t, cy - wh / 2, z + .09), 1.0)
    _box(wl, (cx - ww / 2 - t, cy - wh / 2, z), (cx - ww / 2, cy + wh / 2, z + .09), 1.0)
    _box(wl, (cx + ww / 2, cy - wh / 2, z), (cx + ww / 2 + t, cy + wh / 2, z + .09), 1.0)
    _box(wl, (cx - .02, cy - wh / 2, z), (cx + .02, cy + wh / 2, z + .08), 1.0)
    _box(wl, (cx - ww / 2, cy - .02, z), (cx + ww / 2, cy + .02, z + .08), 1.0)
    _box(wl, (cx - ww / 2 - .13, cy - wh / 2 - .13, z), (cx + ww / 2 + .13, cy - wh / 2 - t, z + .16), 1.0)     # appui
    for sx in (-1, 1):                                                                                          # volets
        x0 = cx + sx * (ww / 2 + t)
        _box(wl, (min(x0, x0 + sx * ww * .5), cy - wh / 2 - t, z), (max(x0, x0 + sx * ww * .5), cy + wh / 2 + t, z + .05), 1.0)
    _extend(wood, wl, yaw, origin)
    _extend(glow, gl, yaw, origin)


def _slab(b: MeshBuilder, top: list, thick_dir: np.ndarray, thick: float, uv_top: list) -> None:
    """Dalle épaisse à partir d'un quad supérieur et d'une direction d'épaisseur (toit à rive visible)."""
    bot = [np.asarray(p, float) - thick_dir * thick for p in top]
    centre = (sum(np.asarray(p, float) for p in top) + sum(bot)) / 8
    n = thick_dir / np.linalg.norm(thick_dir)
    b.quad(top, uv_top, n)
    b.quad(bot[::-1], uv_top[::-1], -n)
    for i in range(4):
        j = (i + 1) % 4
        q = [top[i], top[j], bot[j], bot[i]]
        out = (sum(np.asarray(p, float) for p in q) / 4) - centre
        b.quad(q, [(q[k][0] + q[k][2], q[k][1]) for k in range(4)], out)


def house(seed: int, w: float = 4.0, d: float = 3.0, h: float = 2.4, roof_h: float = 1.6, name: str | None = None) -> Path:
    """Maison à colombage : socle et marche de pierre, murs, pignons, toit épais à débord, faîtière, porte encadrée,
    fenêtres à volets (façade et pignons), cheminée."""
    walls, base, roof, wood, glow = (MeshBuilder() for _ in range(5))
    plinth_h, over, thick = .35, .42, .11
    hw, hd = w / 2, d / 2
    top = plinth_h + h
    ridge = top + roof_h
    _box(base, (-hw - .08, 0, -hd - .08), (hw + .08, plinth_h, hd + .08), 1.0)
    _box(base, (-.75, 0, hd + .08), (.75, .17, hd + .5), 1.0)                       # marche
    _box(walls, (-hw, plinth_h, -hd), (hw, top, hd), 1.0, skip=("-y", "+y"))
    for sx in (1, -1):                                                              # pignons
        walls.tri([(sx * hw, top, -hd), (sx * hw, top, hd), (sx * hw, ridge, 0)], [(-hd, 1 - top), (hd, 1 - top), (0, 1 - ridge)], np.array([sx, 0, 0]))
    slope = np.arctan2(roof_h, hd)
    for sz in (1, -1):                                                              # deux pans épais
        ez = sz * (hd + over)
        ye = top - np.tan(slope) * over
        a, b_ = (-hw - over, ye, ez), (hw + over, ye, ez)
        c_, d_ = (hw + over, ridge + .06, 0), (-hw - over, ridge + .06, 0)
        n = np.cross(np.subtract(b_, a), np.subtract(d_, a))
        n = n if n[1] > 0 else -n
        run = float(np.linalg.norm(np.subtract(d_, a)))
        _slab(roof, [a, b_, c_, d_], n / np.linalg.norm(n), thick, [(0, 1), (w + 2 * over, 1), (w + 2 * over, 1 - run), (0, 1 - run)])
    _box(wood, (-hw - over - .05, ridge, -.13), (hw + over + .05, ridge + .17, .13), 1.0)      # faîtière
    # porte encadrée (façade +z)
    _box(wood, (-.4, plinth_h, hd), (.4, plinth_h + 1.45, hd + .05), 1.0)
    _box(base, (-.55, plinth_h, hd), (-.4, plinth_h + 1.62, hd + .1), 1.0)
    _box(base, (.4, plinth_h, hd), (.55, plinth_h + 1.62, hd + .1), 1.0)
    _box(base, (-.62, plinth_h + 1.45, hd), (.62, plinth_h + 1.62, hd + .12), 1.0)
    _box(wood, (.22, plinth_h + .7, hd + .05), (.3, plinth_h + .78, hd + .09), 1.0)           # poignée
    wy = plinth_h + 1.15
    for wx in (-1, 1):
        if hw > 1.8:
            _window(wood, glow, wx * min(hw - .8, 1.4), wy, hd, 0.0, (0, 0, 0))
    for sx in (1, -1):                                                              # fenêtre de pignon
        _window(wood, glow, 0, wy, 0, np.pi / 2 if sx > 0 else -np.pi / 2, (sx * hw, 0, 0))
    cx = hw * .5                                                                    # cheminée
    _box(base, (cx - .26, top - .3, -.26), (cx + .26, ridge + .55, .26), 1.0, skip=("-y",))
    _box(base, (cx - .34, ridge + .55, -.34), (cx + .34, ridge + .68, .34), 1.0)
    return _export(name or f"house_{seed}", {"base": base.mesh(), "walls": walls.mesh(), "roof": roof.mesh(), "wood": wood.mesh(), "glow": glow.mesh()},
                   seed, {"w": w, "d": d, "h": h, "roof_h": roof_h})


def barrel(seed: int = 1, name: str = "barrel") -> Path:
    cyl = trimesh.creation.cylinder(radius=.28, height=.7, sections=8)
    v = cyl.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T
    bulge = 1 + .12 * (1 - np.abs(v[:, 1]) / .35) ** 2 * (np.abs(v[:, 1]) < .34)
    v = np.stack([v[:, 0] * bulge, v[:, 1] + .35, v[:, 2] * bulge], 1)
    body = trimesh.Trimesh(v, cyl.faces, process=False)
    bands = MeshBuilder()
    _box(bands, (-.01, .17, -.01), (.01, .2, .01), 1.0)
    return _export(name, {"wood": _flat(body), "base": bands.mesh()}, seed, {})


def crate(seed: int = 1, name: str = "crate") -> Path:
    wood, trim = MeshBuilder(), MeshBuilder()
    _box(wood, (-.32, 0, -.32), (.32, .62, .32), 1.0)
    for y0, y1 in ((0, .08), (.54, .62)):
        _box(trim, (-.34, y0, -.34), (.34, y1, .34), 1.0)
    for sx in (-.34, .26):
        _box(trim, (sx, 0, -.34), (sx + .08, .62, .34), 1.0)
    return _export(name, {"wood": wood.mesh(), "base": trim.mesh()}, seed, {})


def fence(seed: int = 1, length: float = 2.0, name: str = "fence") -> Path:
    wood = MeshBuilder()
    for x in (-length / 2, 0.0, length / 2):
        _box(wood, (x - .06, 0, -.06), (x + .06, .78, .06), 1.0)
    for y in (.3, .6):
        _box(wood, (-length / 2, y, -.03), (length / 2, y + .1, .03), 1.0)
    return _export(name, {"wood": wood.mesh()}, seed, {"length": length})


def _blob(g: np.random.Generator, center, radius, squash=.8, sub: int = 2, jitter: float = .22) -> trimesh.Trimesh:
    m = trimesh.creation.icosphere(subdivisions=sub, radius=1.0)
    v = m.vertices * np.array([radius, radius * squash, radius])
    v = v * (1 + jitter * (g.random(len(v))[:, None] - .5))
    v = v + np.asarray(center)
    return trimesh.Trimesh(v, m.faces, process=False)


def _flat(m: trimesh.Trimesh, uv_planar: bool = False) -> trimesh.Trimesh:
    """Sommets non partagés (ombrage plat, facettes visibles façon low-poly)."""
    faces_in = m.faces[:, ::-1] if m.volume < 0 else m.faces      # les permutations d'axes inversent l'orientation
    verts = m.vertices[faces_in].reshape(-1, 3)
    faces = np.arange(len(verts)).reshape(-1, 3)
    out = trimesh.Trimesh(verts, faces, process=False)
    out.visual = TextureVisuals(uv=np.stack([verts[:, 0] + verts[:, 2] * .5, verts[:, 1] + verts[:, 2] * .5], 1))
    return out


def _hull_rock(g: np.random.Generator, center, size: float, flat: float, n: int = 14) -> trimesh.Trimesh:
    """Enveloppe convexe de points aléatoires : facettes planes et arêtes nettes, comme un rocher taillé à gros traits."""
    pts = g.normal(size=(n, 3))
    pts /= np.linalg.norm(pts, axis=1, keepdims=True)
    pts *= (.75 + .5 * g.random((n, 1))) * size
    pts[:, 1] = np.abs(pts[:, 1]) * flat                                # base plate, sommet bas
    pts[:, 1] = np.where(pts[:, 1] < .08 * size, 0.0, pts[:, 1])
    h = trimesh.convex.convex_hull(pts)
    return trimesh.Trimesh(h.vertices + np.asarray(center), h.faces, process=False)


def rock(seed: int, size: float = 1.0, name: str | None = None) -> Path:
    g = rng(seed, "rock")
    parts = [_hull_rock(g, (0, -.05 * size, 0), size * .8, 1.5)]
    for _ in range(int(g.integers(1, 3))):
        parts.append(_hull_rock(g, (g.uniform(-.7, .7) * size, -.05 * size, g.uniform(-.7, .7) * size), size * g.uniform(.3, .5), 1.3, 10))
    return _export(name or f"rock_{seed}", {"rock": _flat(trimesh.util.concatenate(parts))}, seed, {"size": size})


def tree(seed: int, height: float = 3.6, name: str | None = None) -> Path:
    """Arbre : tronc effilé à sections et canopée en amas de blobs facettés (feuillage par texture, pas de cartes alpha)."""
    g = rng(seed, "tree")
    tr = trimesh.creation.cylinder(radius=.2, height=height * .6, sections=6)
    tv = tr.vertices.copy()
    tv[:, 2] += height * .3
    tv[:, :2] *= np.where(tv[:, 2:3] > height * .3, .7, 1.0)
    trunk = trimesh.Trimesh(tv @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T, tr.faces, process=False)  # axe Z -> axe Y
    blobs = []
    top = height * .62
    for i in range(4):
        a = g.uniform(0, 2 * np.pi)
        r = g.uniform(.15, .7)
        blobs.append(_blob(g, (np.cos(a) * r, top + g.uniform(-.1, .9), np.sin(a) * r), g.uniform(.75, 1.05), .78, 2, .45))
    blobs.append(_blob(g, (0, top + 1.05, 0), .85, .8, 2, .4))
    return _export(name or f"tree_{seed}", {"trunk": _flat(trunk), "leaves": _flat(trimesh.util.concatenate(blobs))}, seed, {"height": height})


def pine(seed: int, height: float = 4.6, name: str | None = None) -> Path:
    g = rng(seed, "pine")
    tr = trimesh.creation.cylinder(radius=.16, height=height * .35, sections=5)
    trunk = trimesh.Trimesh(tr.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T + [0, height * .175, 0], tr.faces, process=False)
    cones = []
    tiers = 4
    for i in range(tiers):
        t = i / (tiers - 1)
        c = trimesh.creation.cone(radius=1.05 * (1 - .62 * t), height=1.5 * (1 - .25 * t), sections=7)
        v = c.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T
        v = v * (1 + .12 * (g.random(len(v))[:, None] - .5)) + [0, height * .22 + t * height * .52, 0]
        cones.append(trimesh.Trimesh(v, c.faces, process=False))
    return _export(name or f"pine_{seed}", {"trunk": _flat(trunk), "leaves": _flat(trimesh.util.concatenate(cones))}, seed, {"height": height})


def crystal_cluster(seed: int, name: str | None = None) -> Path:
    g = rng(seed, "crystal_cluster")
    prisms = []
    for i in range(5):
        a = g.uniform(0, 2 * np.pi)
        r = 0 if i == 0 else g.uniform(.25, .5)
        hgt = g.uniform(.6, 1.3) * (1.4 if i == 0 else 1)
        c = trimesh.creation.cone(radius=g.uniform(.13, .2), height=hgt, sections=6)
        tilt = g.uniform(-.35, .35)
        rot = trimesh.transformations.rotation_matrix(tilt, [1, 0, 0]) @ trimesh.transformations.rotation_matrix(g.uniform(0, 3), [0, 0, 1])
        c.apply_transform(rot)
        v = c.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T + [np.cos(a) * r, 0, np.sin(a) * r]
        prisms.append(trimesh.Trimesh(v, c.faces, process=False))
    return _export(name or f"crystal_{seed}", {"crystal": _flat(trimesh.util.concatenate(prisms))}, seed, {})


def lantern_post(seed: int = 1, name: str = "lantern") -> Path:
    post, glow = MeshBuilder(), MeshBuilder()
    _box(post, (-.06, 0, -.06), (.06, 1.5, .06), 1.0)
    _box(post, (-.2, 1.5, -.2), (.2, 1.58, .2), 1.0)
    _box(post, (-.2, 1.9, -.2), (.2, 1.97, .2), 1.0)
    _box(glow, (-.14, 1.58, -.14), (.14, 1.9, .14), 1.0)
    return _export(name, {"wood": post.mesh(), "glow": glow.mesh()}, seed, {})


def well(seed: int = 1, name: str = "well") -> Path:
    """Puits : margelle octogonale de pierre, deux poteaux, traverse, petit toit à deux pans et seau."""
    base, wood, roof = MeshBuilder(), MeshBuilder(), MeshBuilder()
    for k in range(8):
        a = k * np.pi / 4
        seg = MeshBuilder()
        _box(seg, (-.26, 0, .42), (.26, .62, .7), 1.0)
        _extend(base, seg, a, (0, 0, 0))
    _box(base, (-.45, 0, -.45), (.45, .08, .45), 1.0)
    for sx in (-1, 1):
        _box(wood, (sx * .62 - .06, .5, -.06), (sx * .62 + .06, 1.85, .06), 1.0)
    _box(wood, (-.7, 1.45, -.05), (.7, 1.55, .05), 1.0)
    _box(wood, (-.05, 1.3, -.05), (.05, 1.46, .05), 1.0)
    _box(wood, (-.13, .96, -.13), (.13, 1.3, .13), 1.0)                              # seau
    hw_, over, rh = .86, .22, .42
    for sz in (1, -1):
        a_, b_ = (-hw_, 1.82, sz * over * 2.6), (hw_, 1.82, sz * over * 2.6)
        c_, d_ = (hw_, 1.82 + rh, 0), (-hw_, 1.82 + rh, 0)
        n = np.cross(np.subtract(b_, a_), np.subtract(d_, a_))
        n = n if n[1] > 0 else -n
        _slab(roof, [a_, b_, c_, d_], n / np.linalg.norm(n), .07, [(0, 1), (1.7, 1), (1.7, .6), (0, .6)])
    return _export(name, {"base": base.mesh(), "wood": wood.mesh(), "roof": roof.mesh()}, seed, {})


def woodpile(seed: int = 1, name: str = "woodpile") -> Path:
    """Réserve de bois : bûches empilées 4-3-2, abri à un pan."""
    g = rng(seed, "woodpile")
    logs = []
    for row, count in enumerate((4, 3, 2)):
        for i in range(count):
            c = trimesh.creation.cylinder(radius=.13, height=1.1, sections=7)
            v = c.vertices @ np.array([[0, 1, 0], [0, 0, 1], [1, 0, 0]]).T            # axe vers X
            v = v + [0, .14 + row * .23, (i - (count - 1) / 2) * .27 + g.uniform(-.015, .015)]
            logs.append(trimesh.Trimesh(v, c.faces, process=False))
    wood, roof = MeshBuilder(), MeshBuilder()
    for sz in (-.55, .55):
        _box(wood, (-.62, 0, sz - .04), (-.54, 1.05, sz + .04), 1.0)
        _box(wood, (.54, 0, sz - .04), (.62, 1.05, sz + .04), 1.0)
    a_, b_, c_, d_ = (-.78, 1.02, .66), (.78, 1.02, .66), (.78, 1.3, -.66), (-.78, 1.3, -.66)
    n = np.cross(np.subtract(b_, a_), np.subtract(d_, a_))
    n = n if n[1] > 0 else -n
    _slab(roof, [a_, b_, c_, d_], n / np.linalg.norm(n), .06, [(0, 1), (1.6, 1), (1.6, 0), (0, 0)])
    m = trimesh.util.concatenate(logs)
    if m.volume < 0:
        m.invert()
    return _export(name, {"logs": _flat(m), "wood": wood.mesh(), "roof": roof.mesh()}, seed, {})


def bench(seed: int = 1, name: str = "bench") -> Path:
    wood = MeshBuilder()
    _box(wood, (-.7, .38, -.2), (.7, .45, .2), 1.0)
    for sx in (-.6, .52):
        _box(wood, (sx, 0, -.16), (sx + .08, .38, .16), 1.0)
    _box(wood, (-.7, .62, -.22), (.7, .74, -.17), 1.0)
    _box(wood, (-.7, .45, -.22), (.7, .62, -.19), 1.0)
    return _export(name, {"wood": wood.mesh()}, seed, {})


def table_set(seed: int = 1, name: str = "table") -> Path:
    wood = MeshBuilder()
    top = trimesh.creation.cylinder(radius=.5, height=.07, sections=10)
    tv = top.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T + [0, .72, 0]
    parts = [trimesh.Trimesh(tv, top.faces, process=False)]
    _box(wood, (-.05, 0, -.05), (.05, .72, .05), 1.0)
    for ang, d in ((0.4, .85), (2.5, .85), (4.4, .85)):
        c = trimesh.creation.cylinder(radius=.17, height=.4, sections=8)
        v = c.vertices @ np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).T + [np.cos(ang) * d, .2, np.sin(ang) * d]
        parts.append(trimesh.Trimesh(v, c.faces, process=False))
    m = trimesh.util.concatenate(parts)
    if m.volume < 0:
        m.invert()
    return _export(name, {"wood": wood.mesh(), "top": _flat(m)}, seed, {})


def signpost(seed: int = 1, name: str = "signpost") -> Path:
    wood = MeshBuilder()
    _box(wood, (-.05, 0, -.05), (.05, 1.5, .05), 1.0)
    for y, sx in ((1.28, 1), (1.02, -1)):
        _box(wood, (min(0, sx * .62), y, -.09), (max(0, sx * .62), y + .2, -.05), 1.0)
        tip = MeshBuilder()
        tip.tri([(sx * .62, y, -.09), (sx * .62, y + .2, -.09), (sx * .78, y + .1, -.09)], [(0, 0), (0, 1), (1, .5)], np.array([0, 0, -1]))
        tip.tri([(sx * .62, y, -.05), (sx * .62, y + .2, -.05), (sx * .78, y + .1, -.05)], [(0, 0), (0, 1), (1, .5)], np.array([0, 0, 1]))
        _extend(wood, tip, 0.0, (0, 0, 0))
    return _export(name, {"wood": wood.mesh()}, seed, {})


def build_all(seed: int = 42) -> list[Path]:
    out = [house(seed + 1, 4.4, 3.0, 2.4, 1.6, "house_a"), house(seed + 2, 3.4, 3.0, 2.2, 1.4, "house_b"), house(seed + 3, 5.4, 3.4, 2.6, 1.8, "house_c")]
    out += [tree(seed + i, 3.2 + .4 * (i % 3), f"tree_{i}") for i in range(4)]
    out += [pine(seed + 10 + i, 4.2 + .5 * i, f"pine_{i}") for i in range(3)]
    out += [rock(seed + 20 + i, .8 + .35 * i, f"rock_{i}") for i in range(4)]
    out += [crystal_cluster(seed + 30, "crystal_a"), lantern_post(seed), barrel(seed), crate(seed), fence(seed), well(seed), woodpile(seed), bench(seed), table_set(seed), signpost(seed)]
    return out
