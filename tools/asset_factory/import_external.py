"""Import d'assets artistiques externes (dessinés à la main, achetés, issus d'un autre outil) dans le pipeline.

  python -m asset_factory import texture chemin/mousse.png --name moss_hand --size 64 --colors 24
  python -m asset_factory import sprite  chemin/arbre.png  --name oak_hand --dir foliage --colors 32

Règles appliquées (cf. docs/ASSET_GUIDELINES.md) : réduction en pixel art au plus proche voisin (jamais de lissage), palette limitée par
quantification, alpha binarisé pour les sprites, canaux de texture dérivés (normale depuis la luminance, rugosité unie), enregistrement dans
le manifeste avec la mention « external » pour que la provenance reste traçable. Rien n'est inventé : l'image source reste la référence."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from .core import ASSETS, PIXELS_PER_UNIT, register, save_png
from .textures.materials import normal_from_height


def _quantize(img: Image.Image, colors: int) -> Image.Image:
    return img.convert("RGB").quantize(colors=colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")


def import_texture(src: Path, name: str, size: int = 32, colors: int = 32) -> Path:
    img = Image.open(src).convert("RGB").resize((size, size), Image.NEAREST)
    img = _quantize(img, colors)
    alb = np.array(img)
    lum = (alb @ np.array([.299, .587, .114])) / 255.0
    out = ASSETS / "textures" / name
    files = []
    for key, arr in (("albedo", alb), ("normal", normal_from_height(lum, 1.4)), ("roughness", np.full((size, size), 242, np.uint8)),
                     ("height", (lum * 255).astype(np.uint8))):
        save_png(arr, out / f"{key}.png")
        files.append(out / f"{key}.png")
    import json
    (out / "material.json").write_text(json.dumps({"name": name, "size_px": size, "pixels_per_unit": PIXELS_PER_UNIT, "world_size": size / PIXELS_PER_UNIT,
                                                    "channels": [f.stem for f in files], "source": str(src.name), "origin": "external"}, indent=1))
    files.append(out / "material.json")
    register("texture", name, files, 0, {"external": True, "size": size, "colors": colors})
    return out


def import_sprite(src: Path, name: str, folder: str = "foliage", colors: int = 32, scale: float = 1.0) -> Path:
    img = Image.open(src).convert("RGBA")
    if scale != 1.0:
        img = img.resize((max(1, int(img.width * scale)), max(1, int(img.height * scale))), Image.NEAREST)
    alpha = np.array(img)[..., 3] >= 128
    rgb = np.array(_quantize(img, colors))
    cv = np.dstack([rgb, np.where(alpha, 255, 0).astype(np.uint8)])
    out = ASSETS / "sprites" / folder / f"{name}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray(cv, "RGBA").save(out)
    register("sprites", name, [out], 0, {"external": True, "colors": colors})
    return out
