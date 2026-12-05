"""Interface en ligne de commande : python -m asset_factory <commande>."""
from __future__ import annotations

import argparse
import json
import sys

from . import VERSION


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(prog="asset_factory", description=f"HD-2D Asset Factory {VERSION}")
    sub = ap.add_subparsers(dest="cmd", required=True)
    gen = sub.add_parser("generate", help="générer une texture, un mesh ou des sprites")
    gen.add_argument("kind", choices=["texture", "mesh", "sprites"])
    gen.add_argument("--type", default="all", help="nom de la texture/du mesh (all = tous)")
    gen.add_argument("--seed", type=int, default=42)
    gen.add_argument("--size", type=int, default=None, help="résolution en pixels (16, 32, 64, 128)")
    bld = sub.add_parser("build", help="tout régénérer depuis une configuration JSON")
    bld.add_argument("--config", default=None)
    bld.add_argument("--seed", type=int, default=42)
    imp = sub.add_parser("import", help="importer une texture ou un sprite externe (pixel art)")
    imp.add_argument("what", choices=["texture", "sprite"])
    imp.add_argument("src")
    imp.add_argument("--name", required=True)
    imp.add_argument("--size", type=int, default=32)
    imp.add_argument("--colors", type=int, default=32)
    imp.add_argument("--dir", default="foliage")
    imp.add_argument("--scale", type=float, default=1.0)
    prc = sub.add_parser("process", help="traiter des sprites existants")
    prc.add_argument("what", choices=["soften-outline", "recolor"])
    prc.add_argument("src")
    prc.add_argument("dst")
    prc.add_argument("--cell", type=int, default=32)
    prc.add_argument("--hue-from", type=float, nargs=2, default=[150, 205])
    prc.add_argument("--hue-to", type=float, default=2.0)
    prc.add_argument("--sat", type=float, default=1.0)
    prc.add_argument("--val", type=float, default=1.0)
    val = sub.add_parser("validate", help="valider les assets (taille, alpha, cohérence du manifeste)")
    val.add_argument("path", nargs="?", default="assets")
    args = ap.parse_args(argv)

    if args.cmd == "generate":
        return _generate(args.kind, args.type, args.seed, args.size)
    if args.cmd == "import":
        from pathlib import Path
        from .import_external import import_sprite, import_texture
        out = import_texture(Path(args.src), args.name, args.size, args.colors) if args.what == "texture" else import_sprite(Path(args.src), args.name, args.dir, args.colors, args.scale)
        print("importé :", out)
        return 0
    if args.cmd == "process":
        from pathlib import Path
        from .sprites.outline import recolor, soften_outline
        if args.what == "soften-outline":
            print("pixels modifiés :", soften_outline(Path(args.src), Path(args.dst), args.cell))
        else:
            print("pixels recolorés :", recolor(Path(args.src), Path(args.dst), tuple(args.hue_from), args.hue_to, args.sat, args.val))
        return 0
    if args.cmd == "build":
        seed = args.seed
        if args.config:
            seed = json.load(open(args.config)).get("seed", seed)
        for kind in ("texture", "mesh", "sprites"):
            _generate(kind, "all", seed, None)
        return 0
    if args.cmd == "validate":
        from .validation.checks import run
        return run(args.path)
    return 1


def _generate(kind: str, what: str, seed: int, size: int | None) -> int:
    if kind == "texture":
        from .textures.generators import REGISTRY
        from .textures.materials import build
        names = list(REGISTRY) if what == "all" else [what]
        for n in names:
            if n not in REGISTRY:
                print(f"texture inconnue : {n} (disponibles : {', '.join(REGISTRY)})", file=sys.stderr)
                return 2
            print("texture", n, build(n, seed, size))
    elif kind == "mesh":
        from .geometry import builders
        if what == "all":
            for p in builders.build_all(seed):
                print("mesh", p)
        else:
            fn = getattr(builders, what, None)
            if fn is None:
                print(f"mesh inconnu : {what}", file=sys.stderr)
                return 2
            print("mesh", fn(seed))
    else:
        from .sprites.vegetation import build_all as veg
        from .sprites.foliage import build_all as foliage
        from .sprites.signs import build_all as signs
        from .sprites.urban import build_all as urban
        for p in veg(seed) + foliage(seed) + signs(seed) + urban(seed):
            print("sprites", p)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
