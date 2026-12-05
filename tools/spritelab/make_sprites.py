"""Sprites d'Errance : génération SDXL (via l'atelier d'assets de Vesti), détourage, réduction au plus proche voisin,
palette 24 couleurs, poses d'animation générées (marche, roulade, coup, sort) à 2x la résolution du monde.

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
HERO = "small hooded wanderer with a short sword and a lantern, teal cloak, brown belt and boots"
FOES = "small hostile forest spirit creature, round mossy body, glowing red eyes, curved red horns"
GUARD = "huge tragic armored guardian knight with a cracked broken lantern on the belt, dark steel and rust"
# groupe : (taille du sujet, taille de la case, {pose : description}) ; tout est généré à 2x la résolution du monde
GROUPS = {
    "hero": (56, 84, {
        "s": f"{HERO}, seen from the front, standing",
        "s_w1": f"{HERO}, seen from the front, walking, left foot stepping forward",
        "s_w2": f"{HERO}, seen from the front, walking, right foot stepping forward",
        "e": f"{HERO}, side view facing right, standing",
        "e_w1": f"{HERO}, side view facing right, walking, left foot stepping forward",
        "e_w2": f"{HERO}, side view facing right, walking, right foot stepping forward",
        "n": f"{HERO}, seen from behind, back of the hood, facing away from the viewer",
        "roll": f"{HERO}, rolling forward in a tumbling dodge roll, curled up into a ball, cloak swirling, motion",
        "attack": f"{HERO}, side view facing right, swinging the sword in a wide slash, sword extended forward, dynamic action pose",
        "cast": f"{HERO}, side view facing right, one hand outstretched casting a fire spell, glowing orange magic orb in the palm",
    }),
    "enemy": (48, 72, {"": FOES, "w1": f"{FOES}, walking, left foot forward", "w2": f"{FOES}, walking, right foot forward"}),
    "boss": (112, 150, {"": GUARD, "w1": f"{GUARD}, walking, left foot forward", "w2": f"{GUARD}, walking, right foot forward"}),
    "chest": (40, 48, {"": "old wooden treasure chest with gold trim and iron corners"}),
    "heart": (28, 32, {"": "glowing red heart pickup with a golden shine"}),
}
STYLE = ("16-bit SNES JRPG pixel art sprite, Link's Awakening and Secret of Mana inspired, top-down three-quarter view, "
         "clean pixels, bold dark outline, rich detailed shading, single character centered, plain flat grey background")
NEG = "photo, realistic, 3d render, blurry, text, watermark, multiple characters, sprite sheet, grid, border, frame"


def bbox_of(im: Image.Image):
    return im.convert("RGBA").getchannel("A").point(lambda a: 255 if a > 40 else 0).getbbox()


def drop_specks(im: Image.Image, ratio: float = .15) -> Image.Image:
    """Supprime les petits objets détachés du corps (lanternes parasites) : composantes plus petites que ratio x la principale."""
    import numpy as np
    from scipy import ndimage
    a = np.array(im.getchannel("A")) > 0
    lab, n = ndimage.label(a, structure=np.ones((3, 3)))
    if n < 2:
        return im
    sizes = ndimage.sum(a, lab, range(1, n + 1))
    keep = np.isin(lab, [i + 1 for i, v in enumerate(sizes) if v >= ratio * sizes.max()])
    out = im.copy()
    out.putalpha(Image.fromarray((keep * 255).astype("uint8")))
    return out


def pixelize(im: Image.Image, k: float, cs: int, colors: int = 24) -> Image.Image:
    """Réduit avec l'échelle k commune au groupe (pas de saut de taille entre poses), palette courte, alpha binaire,
    pieds au bas de la case carrée cs, sujet centré."""
    im = im.convert("RGBA")
    bb = bbox_of(im)
    if bb:
        im = im.crop(bb)
    im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.BOX)
    a = im.getchannel("A").point(lambda v: 255 if v > 110 else 0)
    q = im.convert("RGB").quantize(colors, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGBA")
    q.putalpha(a)
    if q.width > cs or q.height > cs:
        q = q.crop(((q.width - min(q.width, cs)) // 2, 0, (q.width + min(q.width, cs)) // 2, min(q.height, cs)))
    canvas = Image.new("RGBA", (cs, cs))
    canvas.paste(q, ((cs - q.width) // 2, cs - q.height), q)
    return canvas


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
    for g, (size, cs, poses) in GROUPS.items():
        if only and not any(o in g for o in only):
            continue
        k = None
        for pose, desc in poses.items():
            name = f"{g}_{pose}" if pose else g
            raw = m.generate(f"{desc}, {STYLE}", NEG, 1024, 1024, seed, 4, 0.0)
            raw.save(RAW / f"{name}_raw.png")
            cut = cut_background(raw)
            if k is None:                       # la première pose du groupe fixe l'échelle de toutes les autres
                bb = bbox_of(cut) or (0, 0, 1024, 1024)
                k = size / max(bb[2] - bb[0], bb[3] - bb[1])
            sp = pixelize(cut, k, cs)
            sp = sp if pose in ("attack", "cast", "roll") else drop_specks(sp)   # l'épée et la magie peuvent être détachées du corps
            sp.save(OUT / f"{name}.png")
            print(name, "ok", flush=True)


if __name__ == "__main__":
    main()
