"""Transforme une feuille brute 512x512 (sortie de klein_sheet.py) en feuille propre 128x128 : 16 cases de 32x32, fond transparent.

Usage : .venv/bin/python tools/spritelab/slice_sheet.py tools/spritelab/out/sheets/hero_3_raw.png hero
Écrit assets/sprites/<nom>.png. Lignes : bas, gauche, droite, haut. Colonnes 0-2 : marche ; colonne 3 : bras levés, saut gauche, saut droite, couché."""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parent.parent.parent / "assets" / "sprites"


def near_white(p, tol=22) -> bool:
    return p[0] > 255 - tol and p[1] > 255 - tol and p[2] > 255 - tol


def clean_cell(cell: Image.Image) -> Image.Image:
    """Efface le fond : pixels clairs reliés au bord de la case (le blanc enfermé dans le personnage reste)."""
    cell = cell.convert("RGBA")
    w, h = cell.size
    px = cell.load()
    seen = set()
    edge = [(x, y) for x in range(w) for y in (0, h - 1)] + [(x, y) for y in range(h) for x in (0, w - 1)]
    q = deque(p for p in edge if near_white(px[p[0], p[1]]))
    seen.update(q)
    while q:
        x, y = q.popleft()
        px[x, y] = (0, 0, 0, 0)
        for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (x + dx, y + dy)
            if 0 <= n[0] < w and 0 <= n[1] < h and n not in seen and near_white(px[n[0], n[1]]):
                seen.add(n)
                q.append(n)
    return cell


def slice_sheet(raw: Path, name: str) -> Path:
    im = Image.open(raw).convert("RGB").resize((128, 128), Image.NEAREST)
    out = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    for r in range(4):
        for c in range(4):
            out.paste(clean_cell(im.crop((c * 32, r * 32, c * 32 + 32, r * 32 + 32))), (c * 32, r * 32))
    OUT.mkdir(parents=True, exist_ok=True)
    dest = OUT / f"{name}.png"
    out.save(dest)
    return dest


if __name__ == "__main__":
    print(slice_sheet(Path(sys.argv[1]), sys.argv[2]))
