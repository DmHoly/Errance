"""Validation des conventions : textures en puissances de deux basse résolution, PNG sans interpolation visible (palette limitée),
cohérence avec le manifeste. Renvoie un code de sortie non nul en cas d'erreur."""
from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image

from ..core import MANIFEST, ROOT, file_sha

MAX_COLORS = {"albedo": 64}
ALLOWED = (16, 32, 64, 128)


def run(path: str) -> int:
    base = (ROOT / path).resolve()
    errors, warns = [], []
    for png in sorted(base.rglob("*.png")):
        if "characters" in png.parts or "exemple" in png.parts:
            continue
        im = Image.open(png)
        rel = png.relative_to(ROOT)
        if "textures" in png.parts:
            if im.width != im.height or im.width not in ALLOWED:
                errors.append(f"{rel}: taille {im.size} hors convention {ALLOWED}")
            if png.stem == "albedo":
                n = len(np.unique(np.array(im.convert("RGB")).reshape(-1, 3), axis=0))
                if n > MAX_COLORS["albedo"]:
                    warns.append(f"{rel}: {n} couleurs (> {MAX_COLORS['albedo']}) : palette peu maîtrisée")
    if MANIFEST.exists():
        for key, a in json.loads(MANIFEST.read_text())["assets"].items():
            for f, sha in a["files"].items():
                p = ROOT / f
                if not p.exists():
                    errors.append(f"manifeste {key}: {f} manquant")
                elif file_sha(p) != sha:
                    warns.append(f"manifeste {key}: {f} modifié depuis la génération")
    for w in warns:
        print("avertissement", w)
    for e in errors:
        print("ERREUR", e)
    print(f"validation : {len(errors)} erreur(s), {len(warns)} avertissement(s)")
    return 1 if errors else 0
