"""Fabrique de matériaux : écrit les canaux d'une texture (albedo, normal, roughness, height, emission, metallic) dans assets/textures/<nom>/."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np

from ..core import ASSETS, PIXELS_PER_UNIT, register, save_png
from .generators import REGISTRY, Channels


def normal_from_height(h: np.ndarray, strength: float) -> np.ndarray:
    """Normal map (convention Godot / OpenGL, +Y vers le haut de la texture) calculée par différences finies avec raccord périodique."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * .5
    dy_row = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * .5      # dérivée par rangée (vers le bas)
    nx, ny, nz = -dx * strength, dy_row * strength, np.ones_like(h)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    n = np.stack([nx / ln, ny / ln, nz / ln], -1)
    return ((n * .5 + .5) * 255).round().astype(np.uint8)


def build(name: str, seed: int, size: int | None = None) -> Path:
    fn, default_size, _ = REGISTRY[name]
    size = size or default_size
    ch: Channels = fn(seed, size)
    out = ASSETS / "textures" / name
    files = []
    for key, arr in (("albedo", ch.albedo), ("normal", normal_from_height(ch.height, ch.normal_strength)),
                     ("roughness", (ch.roughness * 255).astype(np.uint8)), ("height", (ch.height * 255).astype(np.uint8))):
        save_png(arr, out / f"{key}.png")
        files.append(out / f"{key}.png")
    if ch.emission is not None:
        save_png(ch.emission, out / "emission.png")
        files.append(out / "emission.png")
    if ch.metallic is not None:
        save_png((ch.metallic * 255).astype(np.uint8), out / "metallic.png")
        files.append(out / "metallic.png")
    meta = {"name": name, "size_px": size, "pixels_per_unit": PIXELS_PER_UNIT, "world_size": size / PIXELS_PER_UNIT,
            "channels": [f.stem for f in files], "seed": seed}
    (out / "material.json").write_text(json.dumps(meta, indent=1))
    files.append(out / "material.json")
    register("texture", name, files, seed, {"size": size})
    return out
