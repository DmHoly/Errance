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


def house(seed: int, w: float = 4.0, d: float = 3.0, h: float = 2.4, roof_h: float = 1.5, name: str | None = None) -> Path:
    """Maison à colombage : socle de pierre, murs (plâtre/poutres), toit à deux pans, porte et fenêtres émissives, cheminée."""
    g = rng(seed, "house")
    plinth_h, over = .35, .35
    walls, base, roof, wood, glow = (MeshBuilder() for _ in range(5))
    hw, hd = w / 2, d / 2
    _box(base, (-hw - .08, 0, -hd - .08), (hw + .08, plinth_h, hd + .08), 1.0)
    _box(walls, (-hw, plinth_h, -hd), (hw, plinth_h + h, hd), 1.0, skip=("-y", "+y"))
    top = plinth_h + h
    ridge = top + roof_h
    # pignons (triangles de mur sur +x et -x)
    for sx in (1, -1):
        walls.tri([(sx * hw, top, -hd), (sx * hw, top, hd), (sx * hw, ridge, 0)],
                  [(-hd, 1 - top), (hd, 1 - top), (0, 1 - ridge)], np.array([sx, 0, 0]))
    # toit : deux pans débordants
    run = np.hypot(hd + over, roof_h * (hd + over) / hd)
    for sz in (1, -1):
        zo = sz * (hd + over)
        ye = top - roof_h * over / hd
        p = [(-hw - over, ye, zo), (hw + over, ye, zo), (hw + over, ridge, 0), (-hw - over, ridge, 0)]
        uv = [(0, 0), (w + 2 * over, 0), (w + 2 * over, run), (0, run)]
        roof.quad(p, [(u, 1 - v) for u, v in uv], np.array([0, 1, sz * .6]))
    # porte et fenêtres sur la façade +z
    _box(wood, (-.45, plinth_h, hd), (.45, plinth_h + 1.55, hd + .06), 1.0)
    for wx in (-1.35, 1.35):
        if abs(wx) < hw - .5:
            _box(glow, (wx - .3, plinth_h + 1.0, hd), (wx + .3, plinth_h + 1.6, hd + .05), 1.0)
            _box(wood, (wx - .38, plinth_h + .95, hd), (wx + .38, plinth_h + 1.0, hd + .09), 1.0)
    # cheminée
    cx = hw * .45
    _box(base, (cx - .25, top, -.25), (cx + .25, ridge + .5, .25), 1.0, skip=("-y",))
    return _export(name or f"house_{seed}", {"base": base.mesh(), "walls": walls.mesh(), "roof": roof.mesh(), "wood": wood.mesh(), "glow": glow.mesh()},
                   seed, {"w": w, "d": d, "h": h, "roof_h": roof_h})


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


def rock(seed: int, size: float = 1.0, name: str | None = None) -> Path:
    g = rng(seed, "rock")
    parts = [_blob(g, (0, size * .32, 0), size * .75, .62, 2, .5)]
    for _ in range(int(g.integers(1, 3))):
        parts.append(_blob(g, (g.uniform(-.6, .6) * size, size * .15, g.uniform(-.6, .6) * size), size * g.uniform(.3, .5), .6, 1, .4))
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


def build_all(seed: int = 42) -> list[Path]:
    out = [house(seed + 1, 4.4, 3.0, 2.4, 1.5, "house_a"), house(seed + 2, 3.4, 3.0, 2.2, 1.3, "house_b"), house(seed + 3, 5.4, 3.4, 2.6, 1.7, "house_c")]
    out += [tree(seed + i, 3.2 + .4 * (i % 3), f"tree_{i}") for i in range(4)]
    out += [pine(seed + 10 + i, 4.2 + .5 * i, f"pine_{i}") for i in range(3)]
    out += [rock(seed + 20 + i, .8 + .35 * i, f"rock_{i}") for i in range(4)]
    out += [crystal_cluster(seed + 30, "crystal_a"), lantern_post(seed)]
    return out
