"""Briques communes : racine du projet, graines déterministes, bruit répétable, rampes de palette, manifeste."""
from __future__ import annotations

import hashlib
import json
import zlib
from pathlib import Path

import numpy as np
from PIL import Image

from . import VERSION

ROOT = Path(__file__).resolve().parent.parent.parent          # racine du projet Godot (aucun chemin absolu)
ASSETS = ROOT / "assets"
DATA = ROOT / "data"
MANIFEST = DATA / "manifests" / "assets.json"
PIXELS_PER_UNIT = 32                                           # convention globale de densité de texels (voir docs/ASSET_GUIDELINES.md)

Color = tuple[int, int, int]


def rng(seed: int, *salt: str) -> np.random.Generator:
    """Générateur déterministe : même (seed, salt) donne toujours la même suite, quelle que soit la machine."""
    return np.random.default_rng(np.random.SeedSequence([seed & 0xFFFFFFFF, zlib.crc32("/".join(salt).encode())]))


def _smooth(t: np.ndarray) -> np.ndarray:
    return t * t * (3 - 2 * t)


def tileable_noise(g: np.random.Generator, size: int, cells: int) -> np.ndarray:
    """Bruit de valeur répétable (les bords se raccordent), valeurs dans [0, 1]."""
    lattice = g.random((cells, cells))
    xs = np.arange(size) * cells / size
    i0 = np.floor(xs).astype(int) % cells
    i1 = (i0 + 1) % cells
    f = _smooth(xs - np.floor(xs))
    a = lattice[:, i0] * (1 - f) + lattice[:, i1] * f           # (cells, size) : interpolation en x
    out = a[i0, :] * (1 - f)[:, None] + a[i1, :] * f[:, None]   # (size, size) : interpolation en y
    return out


def fbm(g: np.random.Generator, size: int, base_cells: int, octaves: int = 3) -> np.ndarray:
    """Somme d'octaves de bruit répétable, normalisée dans [0, 1]."""
    total, amp, norm = np.zeros((size, size)), 1.0, 0.0
    for o in range(octaves):
        total += amp * tileable_noise(g, size, base_cells * 2 ** o)
        norm += amp
        amp *= .5
    return total / norm


def hex_color(h: str) -> Color:
    h = h.lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def ramp(*hexes: str) -> np.ndarray:
    """Rampe de couleurs (sombre vers clair) sous forme de tableau (n, 3)."""
    return np.array([hex_color(h) for h in hexes], dtype=np.uint8)


def apply_ramp(t: np.ndarray, colors: np.ndarray) -> np.ndarray:
    """Associe chaque valeur de t dans [0, 1] à une couleur de la rampe, sans interpolation (pixels francs)."""
    idx = np.clip((t * len(colors)).astype(int), 0, len(colors) - 1)
    return colors[idx]


def save_png(arr: np.ndarray, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(arr).save(path, optimize=True)


def file_sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def register(kind: str, name: str, files: list[Path], seed: int, config: dict) -> None:
    """Inscrit un asset dans le manifeste : de quoi le régénérer à l'identique (seed, configuration, version du générateur)."""
    MANIFEST.parent.mkdir(parents=True, exist_ok=True)
    m = json.loads(MANIFEST.read_text()) if MANIFEST.exists() else {"generator_version": VERSION, "assets": {}}
    m["generator_version"] = VERSION
    m["assets"][f"{kind}/{name}"] = {
        "seed": seed, "config": config, "generator_version": VERSION,
        "files": {str(f.relative_to(ROOT)): file_sha(f) for f in files},
    }
    MANIFEST.write_text(json.dumps(m, indent=1, sort_keys=True))
