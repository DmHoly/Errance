"""Tests de l'Asset Factory : déterminisme, conventions de textures, géométries valides, manifeste."""
import sys
from pathlib import Path

import numpy as np
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "tools"))

from asset_factory.core import rng  # noqa: E402
from asset_factory.textures.generators import REGISTRY  # noqa: E402
from asset_factory.textures.materials import normal_from_height  # noqa: E402


@pytest.mark.parametrize("name", list(REGISTRY))
def test_texture_deterministic_and_sized(name):
    fn, size, _ = REGISTRY[name]
    a, b, c = fn(7, size), fn(7, size), fn(8, size)
    assert np.array_equal(a.albedo, b.albedo), "même seed : même texture"
    assert not np.array_equal(a.albedo, c.albedo), "seed différente : texture différente"
    assert a.albedo.shape == (size, size, 3) and size in (16, 32, 64, 128)
    assert len(np.unique(a.albedo.reshape(-1, 3), axis=0)) <= 64, "palette maîtrisée"
    assert 0.0 <= a.height.min() and a.height.max() <= 1.0


def test_rng_is_stable():
    assert rng(1, "x").integers(1_000_000) == rng(1, "x").integers(1_000_000)
    assert rng(1, "x").integers(1_000_000) != rng(1, "y").integers(1_000_000)


def test_normal_map_unit_vectors_and_flat_is_blue():
    n = normal_from_height(np.zeros((8, 8)), 2.0)
    assert tuple(n[0, 0]) == (128, 128, 255)
    h = np.tile(np.linspace(0, 1, 8), (8, 1))
    v = normal_from_height(h, 3.0).astype(float) / 255 * 2 - 1
    assert np.allclose(np.linalg.norm(v, axis=-1), 1.0, atol=.05)


def test_meshes_have_outward_winding(tmp_path, monkeypatch):
    import trimesh
    from asset_factory.geometry import builders
    monkeypatch.setattr(builders, "ASSETS", tmp_path)
    monkeypatch.setattr(builders, "register", lambda *a, **k: None)
    for fn in (builders.tree, builders.pine, builders.rock, builders.crystal_cluster):
        scene = trimesh.load(fn(3))
        for geom in scene.geometry.values():
            assert geom.volume > 0, f"{fn.__name__}: faces inversées"
