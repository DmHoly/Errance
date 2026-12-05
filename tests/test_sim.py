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
