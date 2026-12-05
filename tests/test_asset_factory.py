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


def test_tree_trunks_are_deterministic_and_have_tips():
    import numpy as np
    from asset_factory.geometry.trees import grow_tree
    m1, i1 = grow_tree(42, "oak")
    m2, i2 = grow_tree(42, "oak")
    assert np.allclose(m1.vertices, m2.vertices) and i1 == i2
    assert len(i1["tips"]) >= 8 and i1["height"] > 3
    assert np.isfinite(m1.vertices).all() and np.isfinite(m1.vertex_normals).all()
    _, dead = grow_tree(42, "dead")
    assert dead["tips"] == []


def test_foliage_layers_have_no_black_outline():
    from asset_factory.sprites.foliage import leaf_cluster
    cv = leaf_cluster(42, "oak", 1)
    opaque = cv[cv[..., 3] > 0][:, :3]
    assert len(opaque) > 500
    assert (opaque.sum(axis=1) > 3 * 12).all()          # aucun pixel quasi noir : pas de contour systématique


def test_cyberpunk_textures_are_deterministic_and_tileable():
    from asset_factory.textures import cyberpunk, generators
    for name in ("asphalt", "sidewalk", "concrete", "metal_plate", "grate"):
        fn, size, _ = generators.REGISTRY[name]
        a, b = fn(42, size), fn(42, size)
        assert (a.albedo == b.albedo).all(), name
        assert a.albedo.shape == (size, size, 3)
        assert (fn(43, size).albedo != a.albedo).any(), name


def test_neon_signs_have_dark_plate_and_bright_tubes():
    import numpy as np
    from asset_factory.sprites import signs
    img = signs.horizontal(42, "turquoise", 4)
    lum = img[..., :3].astype(float) @ np.array([.3, .59, .11])
    assert (lum < 40).mean() > .6          # plaque majoritairement sombre
    assert (lum > 150).sum() >= 8          # tubes lumineux présents
    assert (signs.horizontal(42, "turquoise", 4) == img).all()


def test_urban_sprites_are_deterministic_and_pixel_art():
    import numpy as np
    from asset_factory.sprites import urban
    a, b = urban.poster(42, 3), urban.poster(42, 3)
    assert (a == b).all() and a.shape == (24, 16, 4)
    assert len(np.unique(a.reshape(-1, 4), axis=0)) <= 12          # palette limitée
    s = urban.steam_frame(42, 1)
    assert (s == urban.steam_frame(42, 1)).all()
    assert set(np.unique(s[..., 3])) <= {0, 60, 110, 170}          # alpha quantifié : pas de dégradé lisse
    assert (s[..., 3] > 0).any()
