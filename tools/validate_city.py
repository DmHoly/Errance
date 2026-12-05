"""Validation automatique de la composition du biome cyberpunk.

Lance le moteur (rendu réel) sur des graines de référence FIXES, avec et sans directeur artistique, agrège les mesures
(visibilité du personnage, lisibilité du chemin, occlusion, densité, contraste local, masses, palette, stabilité, GPU),
applique les seuils de HD2DCompositionValidator et écrit docs/VALIDATION.md. Les résultats « avec directeur » de la
dernière exécution sont comparés à data/validation/reference.json (--save-reference pour le mettre à jour).

    python tools/validate_city.py [--seeds 7 21 42] [--save-reference]
"""
from __future__ import annotations

import argparse
import json
import os
import statistics
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "/home/mehdi/PycharmProjects/vendor/godot/Godot_v4.7.2-stable_linux.x86_64")
VAL = ROOT / "captures" / "val"
REF = ROOT / "data" / "validation" / "reference.json"
KEYS = ["hero_visibility", "path_visible", "path_contrast", "density", "busy_blocks", "local_contrast", "palette_coherence",
        "overexposed", "flicker", "gpu_ms"]
SCENE_KEYS = ["occlusion_rate", "mass_coherence", "clark_evans", "open_ratio", "buildings", "height_mean", "height_sd"]
# sens des critères : + plus haut = mieux ; - plus bas = mieux ; 0 = à l'intérieur d'une plage
SENSE = {"hero_visibility": "+", "path_visible": "+", "path_contrast": "+", "density": "0", "busy_blocks": "-", "local_contrast": "+",
         "palette_coherence": "+", "overexposed": "-", "flicker": "-", "gpu_ms": "-", "occlusion_rate": "-", "mass_coherence": "+", "open_ratio": "0"}
THRESH = {"hero_visibility": (0.90, None), "path_visible": (0.80, None), "path_contrast": (0.035, None), "occlusion_rate": (None, 0.05), "mass_coherence": (0.15, None),
          "density": (0.03, 0.16), "busy_blocks": (None, 0.45), "local_contrast": (0.045, None),
          "open_ratio": (0.12, 0.55), "palette_coherence": (0.60, None), "overexposed": (None, 0.04), "flicker": (None, 0.5), "gpu_ms": (None, 8.0)}


EXTRA: list[str] = []


def run(seed: int, director: bool) -> dict:
    tag = f"seed{seed}_{'dir' if director else 'nodir'}"
    out = VAL / f"{tag}.json"
    out.unlink(missing_ok=True)
    args = [GODOT, "--path", str(ROOT), "--rendering-driver", "vulkan", "--resolution", "1920x1080", "--", "--validate", f"--seed={seed}"]
    if not director:
        args.append("--nodirector")
    args += EXTRA
    log = subprocess.run(args, capture_output=True, text=True, timeout=900)
    if not out.exists():
        raise SystemExit(f"échec {tag}:\n{log.stdout[-1500:]}\n{log.stderr[-800:]}")
    return json.loads(out.read_text())


def mean_over(runs: list[dict], key: str) -> float:
    vals = [s[key] for r in runs for s in r["shots"] if key in s]
    return statistics.fmean(vals)


def scene_mean(runs: list[dict], key: str) -> float:
    return statistics.fmean(r["scene"][key] for r in runs)


def verdict(key: str, v: float) -> str:
    if key not in THRESH:
        return "info"
    lo, hi = THRESH[key]
    if lo is not None and v < lo:
        return "échec"
    if hi is not None and v > hi:
        return "échec"
    return "ok"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", type=int, nargs="+", default=[7, 21, 42])
    ap.add_argument("--save-reference", action="store_true")
    ap.add_argument("--extra", nargs="*", default=[], help="arguments passés au jeu, ex. --camera=34,30,24,26 --mass=district")
    ap.add_argument("--tag", default="", help="suffixe du fichier de résultats data/validation/<tag>.json")
    a = ap.parse_args()
    EXTRA.extend(a.extra)
    VAL.mkdir(parents=True, exist_ok=True)
    runs = {True: [], False: []}
    for s in a.seeds:
        for d in (False, True):
            print(f"seed {s} directeur={'oui' if d else 'non'} …", flush=True)
            runs[d].append(run(s, d))
    summary = {"seeds": a.seeds, "with": {}, "without": {}}
    for k in KEYS:
        summary["with"][k] = mean_over(runs[True], k)
        summary["without"][k] = mean_over(runs[False], k)
    for k in SCENE_KEYS:
        summary["with"][k] = scene_mean(runs[True], k)
        summary["without"][k] = scene_mean(runs[False], k)
    ref = json.loads(REF.read_text()) if REF.exists() else None
    lines = ["# Validation automatique de la composition (biome cyberpunk)", "",
             f"Graines de référence : {', '.join(map(str, a.seeds))} · 5 scènes par graine (entrée, rue, place, ruelle, fond) · rendu réel 1080p.",
             "Les mêmes graines servent à toutes les itérations : `python tools/validate_city.py`. Seuils : `HD2DCompositionValidator.THRESHOLDS`.", "",
             "| critère | sans directeur | avec directeur | seuil | verdict | vs référence |", "|---|---|---|---|---|---|"]
    for k in KEYS + SCENE_KEYS:
        if k in ("buildings", "height_mean", "height_sd"):
            continue
        lo, hi = THRESH.get(k, (None, None))
        thr = (f"≥ {lo}" if lo is not None else "") + (" " if lo is not None and hi is not None else "") + (f"≤ {hi}" if hi is not None else "")
        w, wo = summary["with"][k], summary["without"][k]
        delta = ""
        if ref and k in ref.get("with", {}):
            delta = f"{w - ref['with'][k]:+.3f}"
        lines.append(f"| {k} | {wo:.3f} ({verdict(k, wo)}) | **{w:.3f}** | {thr} | {verdict(k, w)} | {delta} |")
    lines += ["", "## Par scène (avec directeur, moyenne des graines)", "", "| scène | héros visible | chemin vu | contraste chemin | densité | contraste local | palette | flicker | GPU ms |", "|---|---|---|---|---|---|---|---|---|"]
    for i, name in enumerate(["entree", "rue", "place", "ruelle", "fond"]):
        row = [statistics.fmean(r["shots"][i][k] for r in runs[True]) for k in ("hero_visibility", "path_visible", "path_contrast", "density", "local_contrast", "palette_coherence", "flicker", "gpu_ms")]
        lines.append(f"| {name} | " + " | ".join(f"{v:.3f}" for v in row) + " |")
    lines += ["", "Captures : `captures/val/seed<N>_<dir|nodir>_<scène>.png`."]
    (ROOT / "docs").mkdir(exist_ok=True)
    (ROOT / "docs" / "VALIDATION.md").write_text("\n".join(lines) + "\n")
    (VAL / "summary.json").write_text(json.dumps(summary, indent=1))
    if a.save_reference or ref is None:
        REF.parent.mkdir(parents=True, exist_ok=True)
        REF.write_text(json.dumps(summary, indent=1))
    print("\n".join(lines))


if __name__ == "__main__":
    main()
