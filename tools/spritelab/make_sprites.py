"""Sprites d'Errance : génération SDXL (via l'atelier d'assets de Vesti), détourage, réduction au plus proche voisin,
palette 16 couleurs, puis frames d'animation par transformations.

Usage : <venv-lab>/bin/python tools/spritelab/make_sprites.py [--only hero ...] [--seed N] [--size 32]
Variables : ASSETLAB (dossier tools/assetlab de Vesti, défaut ../Vesti/tools/assetlab)"""
from __future__ import annotations

import os
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent.parent
LAB = Path(os.environ.get("ASSETLAB") or ROOT.parent / "Vesti" / "tools" / "assetlab")
OUT = ROOT / "assets" / "sprites"
RAW = ROOT / "tools" / "spritelab" / "out"
STYLE = ("16-bit SNES JRPG pixel art sprite, Link's Awakening and Secret of Mana inspired, top-down three-quarter view, "
         "chunky pixels, bold dark outline, limited rich colour palette, single character centered, plain flat grey background")
NEG = "photo, realistic, 3d render, blurry, text, watermark, multiple characters, sprite sheet, grid, border, frame"
# nom : (prompt, taille en px)
SUBJECTS = {
    "hero_s": ("small hooded wanderer with a short sword and a lantern, teal cloak, seen from the front", 28),
    "hero_n": ("small hooded wanderer with a short sword, teal cloak, seen from behind", 28),
    "hero_e": ("small hooded wanderer with a short sword and a lantern, teal cloak, side view facing right", 28),
    "enemy": ("small hostile forest spirit creature, round body, glowing red eyes, mossy horns", 24),
    "boss": ("huge tragic armored guardian knight with a cracked broken lantern on the belt, dark steel and rust", 56),
    "chest": ("old wooden treasure chest with gold trim", 20),
    "heart": ("glowing red heart pickup", 14),
}


def pixelize(im: Image.Image, size: int, colors: int = 16) -> Image.Image:
    """Recadre sur le sujet, réduit (moyenne puis plus proche voisin), force une palette courte, alpha binaire."""
    im = im.convert("RGBA")
    bbox = im.getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()
    if bbox:
        im = im.crop(bbox)
    w, h = im.size
    k = size / max(w, h)
    im = im.resize((max(1, round(w * k)), max(1, round(h * k))), Image.BOX)
    a = im.getchannel("A").point(lambda v: 255 if v > 110 else 0)
    q = im.convert("RGB").quantize(colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGBA")
    q.putalpha(a)
    canvas = Image.new("RGBA", (size, size))
    canvas.paste(q, ((size - q.width) // 2, size - q.height), q)     # posé au bas de la case
    return canvas


def walk_frames(base: Image.Image) -> list[Image.Image]:
    """4 images de marche par transformations : pas gauche, neutre, pas droit, neutre (rebond d'un pixel et léger écrasement)."""
    w, h = base.size
    out = []
    for dy, sq in ((0, 0), (-1, 1), (0, 0), (-1, -1)):
        f = Image.new("RGBA", (w, h))
        body = base.resize((w + sq, h), Image.NEAREST) if sq else base
        f.paste(body, ((w - body.width) // 2, dy), body)
        out.append(f)
    return out


def main() -> None:
    a = sys.argv[1:]
    only = a[a.index("--only") + 1:] if "--only" in a else []
    seed = int(a[a.index("--seed") + 1]) if "--seed" in a else 5
    sys.path.insert(0, str(LAB))
    import backend
    from app import cut_background
    cfg = {"preset": "sdxl-lightning", "model_path": ""}
    m = backend.make("sdxl-lightning")
    m.load(cfg, print)
    OUT.mkdir(parents=True, exist_ok=True)
    RAW.mkdir(parents=True, exist_ok=True)
    for name, (prompt, size) in SUBJECTS.items():
        if only and not any(o in name for o in only):
            continue
        raw = m.generate(f"{prompt}, {STYLE}", NEG, 1024, 1024, seed, 4, 0.0)
        raw.save(RAW / f"{name}_raw.png")
        sp = pixelize(cut_background(raw), size)
        sp.save(OUT / f"{name}.png")
        if name.startswith(("hero", "enemy", "boss")):
            fr = walk_frames(sp)
            sheet = Image.new("RGBA", (size * 4, size))
            for i, f in enumerate(fr):
                sheet.paste(f, (i * size, 0))
            sheet.save(OUT / f"{name}_walk.png")
        print(name, "ok", flush=True)


if __name__ == "__main__":
    main()
