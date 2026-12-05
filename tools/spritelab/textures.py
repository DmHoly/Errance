"""Textures de sol en pixel art : génération SDXL (atelier d'assets de Vesti), rendues parfaitement répétables,
réduites au plus proche voisin et à palette courte, rangées dans assets/tiles/.

Usage : <venv-lab>/bin/python tools/spritelab/textures.py [--only nom ...] [--seed N]"""
from __future__ import annotations

import os
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent.parent
LAB = Path(os.environ.get("ASSETLAB") or ROOT.parent / "Vesti" / "tools" / "assetlab")
OUT = ROOT / "assets" / "tiles"
STYLE = ("top-down seamless tileable ground texture, hand-painted 16-bit pixel art, HD-2D game, Octopath Traveler, "
         "rich detail, warm sunlight, flat orthographic view from above, no objects, no characters, no perspective, no horizon")
TEX = {
    "grass_forest": "lush deep green grass with moss patches, small clover, scattered fallen leaves, darker tufts",
    "grass_meadow": "bright green meadow grass with tiny white and yellow flowers and tall grass blades",
    "ruins": "dry cracked sandy dirt ground with small pebbles, dusty worn flagstones, sparse weeds",
    "marsh": "muddy damp teal-green marsh ground with puddles, wet moss, reeds roots",
    "path": "old cobblestone path, warm brown and grey rounded stones, grass between the stones",
}
SIZE = 128                      # pixels du motif (4 x 4 cases de 32 px d'écran de jeu)


def make_tileable(im: Image.Image) -> Image.Image:
    """Rend l'image répétable : on décale de moitié et on fond les coutures avec un masque en cosinus."""
    import numpy as np
    a = np.asarray(im.convert("RGB"), dtype=np.float32)
    h, w, _ = a.shape
    sh = np.roll(np.roll(a, h // 2, 0), w // 2, 1)
    y = np.abs(np.linspace(-1, 1, h))[:, None]
    x = np.abs(np.linspace(-1, 1, w))[None, :]
    m = (np.minimum(1.0, np.maximum(x, y) * 1.0))[..., None]          # 0 au centre, 1 sur les bords
    m = np.clip(((np.maximum(x, y)) ** 2) * 1.0, 0, 1)[..., None]
    out = a * (1 - m) + sh * m
    return Image.fromarray(out.clip(0, 255).astype("uint8"))


def main() -> None:
    a = sys.argv[1:]
    only = a[a.index("--only") + 1:] if "--only" in a else []
    seed = int(a[a.index("--seed") + 1]) if "--seed" in a else 11
    sys.path.insert(0, str(LAB))
    import backend
    m = backend.make("sdxl-lightning")
    m.load({"preset": "sdxl-lightning", "model_path": ""}, print)
    OUT.mkdir(parents=True, exist_ok=True)
    for name, desc in TEX.items():
        if only and name not in only:
            continue
        raw = m.generate(f"{desc}, {STYLE}", "photo, text, border, frame, object, character, horizon, shadow of objects", 1024, 1024, seed, 4, 0.0)
        raw.save(OUT / f"{name}_raw.png")
        if name == "path":                      # pavés plus gros : on recadre le centre avant de réduire
            raw = raw.crop((256, 256, 768, 768)).resize((1024, 1024), Image.LANCZOS)
        t = make_tileable(raw).resize((SIZE, SIZE), Image.BOX)
        t = t.quantize(40, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
        t.save(OUT / f"{name}.png")
        print(name, "ok", flush=True)


if __name__ == "__main__":
    main()
