from errance import meta
from errance.sim import World


def test_earned_rewards_distance_and_bosses():
    assert meta.earned(0, 0, 0) == 0
    assert meta.earned(10, 15, 1) == 35


def test_buy_spends_fragments_and_stops_at_max():
    s = {"fragments": 100, "perks": {}}
    assert meta.buy(s, "coeur") and s["fragments"] == 97 and meta.level(s, "coeur") == 1
    assert meta.buy(s, "coeur") and meta.buy(s, "coeur")
    assert meta.cost(s, "coeur") is None and not meta.buy(s, "coeur")
    poor = {"fragments": 1, "perks": {}}
    assert not meta.buy(poor, "main") and poor["fragments"] == 1


def test_perks_shape_a_new_world():
    w = World(1, {"coeur": 2, "main": 1, "fiole": 1, "pas": 1, "sablier": 1, "relique": 1})
    p = w.player
    assert p.max_hp >= 10 and p.hp == p.max_hp and p.damage >= 2 and p.max_mana >= 3
    assert p.speed > 78 and p.dash_k < 1 and len(p.relics) == 1 and not w.events
