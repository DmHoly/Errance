from errance.sim import BOSS_EVERY, DT, FLOOR, GH, GW, PX_H, PX_W, Enemy, Input, World, gen_room


def run(w, n, **kw):
    for _ in range(n):
        w.step(Input(**kw))


def test_rooms_are_deterministic_and_open_on_every_side():
    a, b = gen_room(7, 3, -2, 5), gen_room(7, 3, -2, 5)
    assert a.tiles == b.tiles and a.spawns == b.spawns
    for r in (gen_room(s, x, y, d) for s in (1, 2) for x in (-1, 0, 4) for y in (0, 3) for d in (1, 5, 9, 10)):
        assert all(r.tiles[0][x] == FLOOR and r.tiles[GH - 1][x] == FLOOR for x in range(6, 10))
        assert all(r.tiles[y][0] == FLOOR and r.tiles[y][GW - 1] == FLOOR for y in range(5, 9))
        assert r.tiles[7][8] == FLOOR


def test_walking_to_the_edge_creates_a_new_panel():
    w = World(1)
    run(w, 200, mx=1.0)                    # vers l'est, par l'ouverture du centre
    assert w.pos == (1, 0) and w.depth == 1
    run(w, 200, mx=-1.0)
    assert w.pos == (0, 0) and w.depth == 1  # revenir ne compte pas


def test_boss_closes_the_panel_until_defeated():
    w = World(1)
    for i in range(1, BOSS_EVERY + 1):
        w.depth = i - 1
        w._enter(i, 0)
    assert w.room.boss and w.locked
    w.player.x, w.player.y = PX_W - 2, 100
    run(w, 30, mx=1.0)
    assert w.pos == (BOSS_EVERY, 0)
    for e in w.enemies:
        e.hp = 0
    run(w, 2)
    assert not w.locked


def test_sword_hits_once_per_swing_and_enemy_dies():
    w = World(1)
    w.enemies.append(Enemy(w.player.x, w.player.y + 14, hp=2, state="recover"))
    w.step(Input(attack=True))
    run(w, 30)
    foes = [e for e in w.enemies]
    assert not foes or foes[0].hp == 1      # un seul coup porté, pas un par image
    foes[0].x, foes[0].y, foes[0].kx, foes[0].ky, foes[0].stun = w.player.x, w.player.y + 14, 0, 0, 0   # on le replace à portée
    w.step(Input(attack=True))
    run(w, 40)
    assert not w.enemies


def test_hit_gives_invulnerability_frames():
    w = World(1)
    w.enemies.append(Enemy(w.player.x + 4, w.player.y, hp=5, state="lunge"))
    run(w, 5)
    assert w.player.hp == 5 and w.player.inv > 0
    run(w, 20)
    assert w.player.hp == 5                # pas de deuxième coup pendant l'invulnérabilité


def test_dash_moves_faster_and_has_cooldown():
    w = World(1)
    x0 = w.player.x
    w.step(Input(mx=1.0, dash=True))
    run(w, 8, mx=1.0)
    assert w.player.x - x0 > 25
    assert w.player.dash_cd > 0


def test_player_dies_and_world_stops():
    w = World(1)
    w.player.hp = 1
    w.enemies.append(Enemy(w.player.x, w.player.y, hp=5, state="lunge"))
    run(w, 3)
    assert w.dead and "death" in w.events
    x = w.player.x
    run(w, 10, mx=1.0)
    assert w.player.x == x


def test_windup_locks_aim_then_lunge_goes_where_it_pointed():
    from errance.sim import LOCK, WINDUP
    w = World(1)
    p = w.player
    e = Enemy(p.x + 40, p.y, hp=5, state="chase")
    w.enemies.append(e)
    for _ in range(200):
        w.step(Input())
        if e.state == "windup" and e.t >= WINDUP * LOCK:
            break
    assert e.state == "windup"
    locked = e.dir
    p.y += 30                              # le joueur change de place après le verrouillage
    for _ in range(40):
        w.step(Input())
        if e.state == "lunge":
            break
    assert e.state == "lunge" and e.dir == locked


def test_hearts_heal_and_drop_with_pity():
    from errance.sim import Pickup
    w = World(1)
    w.player.hp = 3
    w.pickups.append(Pickup(w.player.x, w.player.y))
    w.step(Input())
    assert w.player.hp == 5 and not w.pickups and "heal" in w.events
    w.player.hp = w.player.max_hp          # pleine vie : le cœur reste au sol
    w.pickups.append(Pickup(w.player.x, w.player.y))
    w.step(Input())
    assert len(w.pickups) == 1
    drops = 0
    for i in range(12):                    # au moins un cœur toutes les 4 morts
        w.pickups.clear()
        e = Enemy(30, 30, hp=0)
        w.enemies.append(e)
        w.step(Input())
        drops += bool(w.pickups)
    assert drops >= 3


def test_boss_leaves_two_hearts():
    w = World(1)
    for i in range(1, BOSS_EVERY + 1):
        w.depth = i - 1
        w._enter(i, 0)
    for e in w.enemies:
        e.hp = 0
    w.step(Input())
    assert sum(k.kind == "heart" for k in w.pickups) == 2


def test_magic_costs_a_charge_hits_and_regens():
    w = World(1)
    w.enemies.append(Enemy(w.player.x, w.player.y + 60, hp=3, state="recover"))
    w.player.face = (0, 1)
    w.step(Input(magic=True))
    assert w.player.mana < 1.1 and w.bolts
    run(w, 60)
    assert not w.bolts and w.enemies[0].hp == 1   # 1 dégât de base + 1 de magie
    w.enemies.clear()
    w.player.mana = 0.0
    w.step(Input(magic=True))
    assert not w.bolts                            # sans charge, rien ne part
    run(w, 600)
    assert w.player.mana >= 1                     # la magie se régénère


def test_chest_gives_relic_and_boss_leaves_one():
    from errance.sim import Pickup, RELICS
    w = World(1)
    w.pickups.append(Pickup(w.player.x, w.player.y, kind="chest"))
    w.step(Input())
    assert len(w.player.relics) == 1 and w.player.relics[0] in RELICS and "relic" in w.events
    for i in range(1, BOSS_EVERY + 1):
        w.depth = i - 1
        w._enter(i, 0)
    for e in w.enemies:
        e.hp = 0
    w.step(Input())
    assert sum(k.kind == "chest" for k in w.pickups) == 1


def test_relics_change_stats():
    w = World(1)
    p = w.player
    for _ in range(len(__import__("errance.sim", fromlist=["x"]).RELICS)):
        w._relic()
    assert p.damage == 2 and p.max_hp == 8 and p.max_mana == 3 and p.speed > 78 and p.dash_k < 1


def test_a_chest_is_guaranteed_at_depth_3_and_8():
    for d in (3, 8, 13):
        for rx in range(5):
            assert gen_room(1, rx, 0, d).chest is not None


def test_arena_is_sealed_until_cleared_then_rewards():
    w = World(1)
    d = next(d for d in range(2, 60, 4) if gen_room(1, 0, 0, d).spawns)
    w.depth = d - 1
    w._enter(1, 0)
    assert w.room.arena and w.enemies and w.locked
    w.player.x, w.player.y = PX_W - 2, 100
    run(w, 20, mx=1.0)
    assert w.pos == (1, 0)                       # scellé : impossible de fuir
    for e in w.enemies:
        e.hp = 0
    run(w, 2)
    assert not w.locked and any(k.kind == "chest" for k in w.pickups) and "clear" in w.events


def test_fighting_pays_more_than_walking():
    from errance.meta import earned
    w = World(1)
    w.depth = 12
    for _ in range(5):
        w.enemies.append(Enemy(30, 30, hp=0))
        w.step(Input())
    assert w.souls >= 5 * 3 and earned(12, w.souls, 0) > earned(12, 0, 0) + 15
