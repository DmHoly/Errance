"""Génère la musique d'Errance avec ACE-Step 1.5 (local), boucle chaque piste sans coupure et l'écrit en OGG dans assets/audio/.

Usage : <venv-ace>/bin/python tools/musiclab/gen_music.py [--only motif ...] [--seed N] [--duration 90]
Variables : ACESTEP_DIR (dépôt ACE-Step cloné, défaut ../vendor/acestep15)"""
from __future__ import annotations

import os
import sys
import time
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parent.parent.parent
ACE = Path(os.environ.get("ACESTEP_DIR") or ROOT.parent / "vendor" / "acestep15")
OUT = ROOT / "assets" / "audio"
RAW = ROOT / "tools" / "musiclab" / "out"
END = "no vocals, no singing, instrumental, seamless loop, game soundtrack"

TRACKS = {
    "marche": "melancholic 16-bit JRPG overworld theme, lone piano melody, soft strings, gentle flute, slow tempo, wistful and lonely, sparse notes with silences, nostalgic Super Nintendo era, " + END,
    "foyer": "tender lullaby, warm music box and soft piano, quiet strings, hearth fire warmth, fragile and intimate, slow, nostalgic 16-bit RPG town theme, " + END,
    "gardien": "epic tragic boss battle, driving taiko drums, dark brass, fast urgent strings, dark choir pads, powerful and mournful, 16-bit JRPG final boss energy, minor key, " + END,
    "defaite": "somber elegiac piano, fading pads, a single cello, loss and quiet return, slow, " + END,
}


def loopify(x: np.ndarray, sr: int, fade: float = 4.0) -> np.ndarray:
    """Fondu croisé de la fin sur le début : la piste se répète sans coupure."""
    n = int(fade * sr)
    if len(x) <= 3 * n:
        return x
    head, tail, body = x[:n], x[-n:], x[:-n]
    t = np.linspace(0, 1, n, dtype=np.float32)[:, None] if x.ndim > 1 else np.linspace(0, 1, n, dtype=np.float32)
    body = body.copy()
    body[:n] = head * np.sqrt(t) + tail * np.sqrt(1 - t)   # puissance constante
    return body


def level(x: np.ndarray, rms: float = 0.09, peak: float = 0.85) -> np.ndarray:
    g = rms / max(1e-6, float(np.sqrt((x ** 2).mean())))
    g = min(g, peak / max(1e-6, float(np.abs(x).max())))
    return x * g


def to_ogg(y: np.ndarray, sr: int, dest: Path) -> None:
    """OGG Vorbis via ffmpeg (l'encodeur de libsndfile plante sur certaines installations)."""
    import subprocess
    tmp = dest.with_suffix(".wav")
    sf.write(tmp, y, sr, subtype="PCM_16")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(tmp), "-c:a", "libvorbis", "-q:a", "4", str(dest)], check=True)
    tmp.unlink()


def main() -> None:
    a = sys.argv[1:]
    only = a[a.index("--only") + 1:] if "--only" in a else []
    seed = int(a[a.index("--seed") + 1]) if "--seed" in a else 7
    dur = float(a[a.index("--duration") + 1]) if "--duration" in a else 90.0
    sys.path.insert(0, str(ACE))
    os.chdir(ACE)
    from acestep.handler import AceStepHandler
    from acestep.inference import GenerationConfig, GenerationParams, generate_music
    h = AceStepHandler()
    msg, ok = h.initialize_service(project_root=str(ACE), config_path="acestep-v15-turbo", device="auto", offload_to_cpu=False)
    if not ok:
        raise SystemExit(msg)
    OUT.mkdir(parents=True, exist_ok=True)
    RAW.mkdir(parents=True, exist_ok=True)
    for name, cap in TRACKS.items():
        if only and not any(o in name for o in only):
            continue
        t0 = time.time()
        r = generate_music(h, None, GenerationParams(caption=cap, lyrics="[Instrumental]", instrumental=True, duration=dur, inference_steps=8,
                           thinking=False, use_cot_metas=False, use_cot_caption=False, use_cot_language=False, seed=seed),
                           GenerationConfig(batch_size=1, audio_format="flac"), save_dir=str(RAW))
        if not r.success:
            print(f"{name} : échec {r.error}", flush=True)
            continue
        x, sr = sf.read(r.audios[0]["path"], dtype="float32")
        y = level(loopify(x, sr))
        to_ogg(y, sr, OUT / f"music_{name}.ogg")
        print(f"{name} : {len(y) / sr:.0f} s en {time.time() - t0:.0f} s, {(OUT / f'music_{name}.ogg').stat().st_size // 1024} Ko", flush=True)


if __name__ == "__main__":
    main()
