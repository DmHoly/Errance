"""Tests des métriques d'image de l'itération 7 : elles doivent PÉNALISER ce qu'elles prétendent pénaliser."""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))
import urban_metrics as um  # noqa: E402

RNG = np.random.default_rng(3)
H, W = 270, 480


def blobs():
    """Seulement de grandes formes : quelques grands aplats."""
    a = np.zeros((H, W))
    a[40:200, 60:220] = 0.8
    a[100:250, 260:440] = 0.5
    return a


def noise():
    """Seulement du bruit haute fréquence."""
    return RNG.random((H, W))


def multi():
    """Grandes masses + éléments moyens + détails fins."""
    a = blobs() * 0.6
    for _ in range(260):
        y, x = int(RNG.integers(0, H - 20)), int(RNG.integers(0, W - 20))
        s = int(RNG.integers(5, 18))
        a[y:y + s, x:x + s] += float(RNG.uniform(-0.3, 0.3))
    for _ in range(900):                                       # petits éléments (fenêtres, enseignes, détails)
        y, x = int(RNG.integers(0, H - 4)), int(RNG.integers(0, W - 4))
        a[y:y + 2, x:x + 3] += float(RNG.uniform(-0.4, 0.4))
    return np.clip(a, 0, 1)


def test_richness_penalises_only_large_or_only_noise():
    r_multi = um.multi_scale_richness(multi())["multi_scale_richness"]
    r_blob = um.multi_scale_richness(blobs())["multi_scale_richness"]
    r_noise = um.multi_scale_richness(noise())["multi_scale_richness"]
    assert r_multi > r_blob + 0.15
    assert r_multi > r_noise + 0.15


def test_richness_independent_of_global_brightness():
    a = multi()
    r1 = um.multi_scale_richness(a)["multi_scale_richness"]
    r2 = um.multi_scale_richness(a * 0.5)["multi_scale_richness"]
    assert abs(r1 - r2) < 1e-6        # l'énergie totale ne compte pas : on ne gagne rien à éclaircir l'image


def test_periodicity_detects_regular_windows():
    a = np.zeros((H, W))
    for x in range(0, W, 20):
        a[:, x:x + 8] = 1.0                   # fenêtres à pas constant
    assert um.periodicity(a)["periodicity"] > 0.6
    assert um.periodicity(noise())["periodicity"] < 0.25
    assert um.periodicity(multi())["periodicity"] < 0.55
