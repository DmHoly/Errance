"""Métriques d'IMAGE de l'itération 7, calculées sur les captures PNG réelles (donc applicables aux captures des itérations précédentes).

- multi_scale_richness : répartition de l'énergie de détail sur trois échelles (fin / moyen / grossier) d'une pyramide laplacienne.
  1 = énergie équilibrée entre les trois échelles ; proche de 0 = seulement de grandes formes OU seulement du bruit haute fréquence.
  Chaque échelle doit porter au moins 10 % de l'énergie de détail, le fin au plus 90 % ; indifférente à l'énergie totale (luminosité globale).
- periodicity : plus fort pic d'autocorrélation (lags 6..80 px) du gradient, sur des bandes horizontales et verticales ; détecte fenêtres et motifs
  répétés à pas constant. 0 = aucun motif périodique, 1 = motif strictement périodique.

    python tools/urban_metrics.py captures/val/seed7_dir_rue.png ...
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

THRESHOLDS = {"multi_scale_richness": ("min", 0.50), "periodicity": ("max", 0.55)}


def luminance(img: Image.Image, width: int = 480) -> np.ndarray:
    im = img.convert("RGB")
    h = round(im.height * width / im.width)
    a = np.asarray(im.resize((width, h), Image.BILINEAR), dtype=np.float64) / 255.0
    return a[..., 0] * 0.2126 + a[..., 1] * 0.7152 + a[..., 2] * 0.0722


def _down(a: np.ndarray) -> np.ndarray:
    h, w = (a.shape[0] // 2) * 2, (a.shape[1] // 2) * 2
    a = a[:h, :w]
    return (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]) / 4.0


def _up(a: np.ndarray, shape: tuple[int, int]) -> np.ndarray:
    u = np.repeat(np.repeat(a, 2, axis=0), 2, axis=1)
    out = np.zeros(shape)
    hh, ww = min(shape[0], u.shape[0]), min(shape[1], u.shape[1])
    out[:hh, :ww] = u[:hh, :ww]
    return out


def band_energies(lum: np.ndarray, levels: int = 5) -> list[float]:
    """Énergie (variance) de chaque bande d'une pyramide laplacienne : bande 0 = détails les plus fins."""
    cur, bands = lum, []
    for _ in range(levels - 1):
        nxt = _down(cur)
        up = _up(nxt, cur.shape)
        h, w = min(cur.shape[0], up.shape[0]), min(cur.shape[1], up.shape[1])
        bands.append(float(np.mean((cur[:h, :w] - up[:h, :w]) ** 2)))
        cur = nxt
    bands.append(float(np.var(cur)))
    return bands


def multi_scale_richness(lum: np.ndarray) -> dict:
    """Parts d'énergie fine / moyenne / grossière. Chaque échelle doit porter au moins 10 % de l'énergie de détail (sinon il manque une
    échelle : seulement de grandes formes, ou seulement du bruit), et le fin ne doit pas dépasser 90 % (bruit haute fréquence).
    richness = min(1, part_min / 0.10) x clip((0,9 - part_fine) / 0,3, 0, 1). Indifférent à l'énergie totale (donc à la luminosité globale)."""
    e = band_energies(lum)
    fine, mid, coarse = e[0] + e[1], e[2], e[3] + e[4]
    tot = fine + mid + coarse + 1e-12
    sf, sm, sc = fine / tot, mid / tot, coarse / tot
    richness = float(min(1.0, min(sf, sm, sc) / 0.10) * np.clip((0.9 - sf) / 0.3, 0.0, 1.0))
    return {"multi_scale_richness": richness, "share_fine": float(sf), "share_mid": float(sm), "share_coarse": float(sc)}


def _peak(sig: np.ndarray, lo: int = 6, hi: int = 80) -> float:
    s = sig - sig.mean()
    var = float(np.dot(s, s))
    if var < 1e-9:
        return 0.0
    n = len(s)
    best = 0.0
    for lag in range(lo, min(hi, n // 2)):
        c = float(np.dot(s[:-lag], s[lag:])) / var
        prev = float(np.dot(s[:-(lag - 1)], s[lag - 1:])) / var
        nxt = float(np.dot(s[:-(lag + 1)], s[lag + 1:])) / var
        if c > prev and c >= nxt:
            best = max(best, c)
    return best


def periodicity(lum: np.ndarray, strips: int = 12) -> dict:
    gx = np.abs(np.diff(lum, axis=1))
    gy = np.abs(np.diff(lum, axis=0))
    peaks, weights = [], []
    h, w = lum.shape
    for i in range(strips):
        r0, r1 = int(i * (h - 1) / strips), int((i + 1) * (h - 1) / strips)
        row = gx[r0:r1].mean(axis=0)
        peaks.append(_peak(row))
        weights.append(float(row.mean()))
        c0, c1 = int(i * (w - 1) / strips), int((i + 1) * (w - 1) / strips)
        col = gy[:, c0:c1].mean(axis=1)
        peaks.append(_peak(col))
        weights.append(float(col.mean()))
    wts = np.array(weights) + 1e-9
    score = float(np.average(np.clip(peaks, 0, 1), weights=wts))
    return {"periodicity": score}


def measure(path: str | Path) -> dict:
    lum = luminance(Image.open(path))
    out = {}
    out.update(multi_scale_richness(lum))
    out.update(periodicity(lum))
    return out


def verdict(key: str, v: float) -> str:
    if key not in THRESHOLDS:
        return "info"
    kind, thr = THRESHOLDS[key]
    ok = v >= thr if kind == "min" else v <= thr
    return "ok" if ok else "échec"


if __name__ == "__main__":
    res = {p: measure(p) for p in sys.argv[1:]}
    print(json.dumps(res, indent=1))
