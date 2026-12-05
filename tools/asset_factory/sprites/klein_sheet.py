"""Feuilles de sprites en pixel art avec FLUX.2 klein base 4B + LoRA `svntax-dev/pixel_spritesheet_4walk_small_lora_v1` (Apache-2.0).
Une feuille 512x512 = grille 4x4 de personnages 32x32 : 3 images de marche par direction (bas, gauche, droite, haut) + bras levés,
saut gauche, saut droite, couché. Toutes les images viennent du même tirage, donc le personnage reste cohérent.

Usage : <venv-lab>/bin/python tools/spritelab/klein_sheet.py [--only hero spirit ...] [--steps 40]   (les personnages sont dans JOBS)"""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = ROOT / "tools" / "spritelab" / "out" / "sheets"
BASE = "black-forest-labs/FLUX.2-klein-base-4B"
LORA_REPO, LORA_FILE = "svntax-dev/pixel_spritesheet_4walk_small_lora_v1", "pixel_4walk_small_flux2_klein_base_4b_v1.safetensors"
GRID = ("The spritesheet is a 4 by 4 grid of four rows of frames - first row is 3 walking frames facing down and 1 frame both arms raised, "
        "second row is 3 walking frames facing left and 1 frame jumping left, third row is 3 walking frames facing right and 1 frame jumping right, "
        "fourth row is 3 walking frames back view facing up and 1 frame lying on floor.")


def load():
    import torch
    from diffusers import Flux2KleinPipeline
    from huggingface_hub import hf_hub_download
    pipe = Flux2KleinPipeline.from_pretrained(BASE, torch_dtype=torch.bfloat16)
    pipe.load_lora_weights(hf_hub_download(LORA_REPO, LORA_FILE))
    pipe.enable_model_cpu_offload()
    return pipe


def sheet(pipe, desc: str, seed: int, steps: int):
    import torch
    prompt = f"A pixel art spritesheet of {desc}. {GRID}"
    g = torch.Generator("cpu").manual_seed(seed)
    return pipe(prompt=prompt, width=512, height=512, num_inference_steps=steps, guidance_scale=4.0, generator=g).images[0]


JOBS = {
    "hero": ("a small wandering hero with a teal hooded cloak, a short sword on the belt and a glowing lantern, brown boots", [3, 4, 5, 6]),
    "spirit": ("a small mossy green forest spirit creature with curved red horns and glowing red eyes, round body, leaf tuft on the head", [3, 4]),
    "slime": ("a small blue-green swamp slime monster with angry eyes and a toothy mouth", [3, 4]),
    "skeleton": ("a skeleton warrior in rusty armor holding a notched sword, glowing orange eyes", [3, 4]),
    "bat": ("a dark purple bat creature with red eyes and spread wings, floating", [3]),
    "boss": ("a tragic armored guardian knight in dark steel with a cracked lantern on his belt and a great sword", [3, 4, 5]),
}


def main() -> None:
    a = sys.argv[1:]
    steps = int(a[a.index("--steps") + 1]) if "--steps" in a else 40
    only = a[a.index("--only") + 1:] if "--only" in a else list(JOBS)
    OUT.mkdir(parents=True, exist_ok=True)
    pipe = load()
    for name in only:
        desc, seeds = JOBS[name]
        for seed in seeds:
            im = sheet(pipe, desc, seed, steps)
            im.save(OUT / f"{name}_{seed}_raw.png")
            print("ok", name, seed, flush=True)


if __name__ == "__main__":
    main()
