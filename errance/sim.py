"""Simulation pure d'Errance : aucun pygame ici, tout est testable sans écran ni manette."""
from __future__ import annotations

import math
import random
from dataclasses import dataclass, field

TILE, GW, GH = 16, 16, 14                  # un panneau = 16 x 14 cases de 16 px (256 x 224, la résolution d'une Super Nintendo)
PX_W, PX_H = GW * TILE, GH * TILE
DT = 1 / 60
FLOOR, WALL, WATER = 0, 1, 2
BOSS_EVERY = 10                            # un Gardien tous les 10 panneaux découverts
DIRS = {(1, 0): "e", (-1, 0): "o", (0, 1): "s", (0, -1): "n"}


@dataclass
class Input:
    mx: float = 0.0
    my: float = 0.0
    attack: bool = False                   # front montant : un appui = un coup
    dash: bool = False
    magic: bool = False                    # front montant : un appui = un sort


def rect_hit(a, b) -> bool:
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


@dataclass
class Room:
    rx: int
    ry: int
    tiles: list[list[int]]
    spawns: list[tuple[float, float]]
    boss: bool
    biome: int
    hearts: list[tuple[float, float]] = field(default_factory=list)
    chest: tuple[float, float] | None = None
    arena: bool = False                    # panneau scellé tant qu'il reste des ennemis ; un coffre récompense la victoire

    def solid(self, tx: int, ty: int) -> bool:
        if 0 <= tx < GW and 0 <= ty < GH:
            return self.tiles[ty][tx] != FLOOR
        return False                       # hors panneau : on laisse passer, c'est la lisière qui décide


def room_rng(seed: int, rx: int, ry: int) -> random.Random:
    return random.Random((seed * 73856093) ^ (rx * 19349663) ^ (ry * 83492791) ^ 0x5EED)


def gen_room(seed: int, rx: int, ry: int, depth: int) -> Room:
    """Un panneau naît de (graine, x, y) : le revisiter redonne exactement le même décor."""
    r = room_rng(seed, rx, ry)
    boss = depth > 0 and depth % BOSS_EVERY == 0
    t = [[FLOOR] * GW for _ in range(GH)]
    for x in range(GW):
        t[0][x] = t[GH - 1][x] = WALL
    for y in range(GH):
        t[y][0] = t[y][GW - 1] = WALL
    for x in range(6, 10):                 # lisières ouvertes au centre des quatre côtés
        t[0][x] = t[GH - 1][x] = FLOOR
    for y in range(5, 9):
        t[y][0] = t[y][GW - 1] = FLOOR
    biome = r.randrange(4)
    kind = WATER if biome in (1, 3) else WALL
    if boss:
        for x, y in ((3, 3), (12, 3), (3, 10), (12, 10)):
            t[y][x] = t[y][x + 1] = t[y + 1][x] = t[y + 1][x + 1] = WALL
    elif depth > 0:
        for _ in range(r.randint(4, 9)):
            w, h = r.choice(((1, 1), (2, 1), (1, 2), (2, 2)))
            x, y = r.randint(2, GW - 2 - w), r.randint(2, GH - 2 - h)
            if any((5 <= yy <= 8) or (6 <= xx <= 9) for yy in range(y, y + h) for xx in range(x, x + w)):
                continue                   # les deux axes d'ouvertures restent libres : on traverse toujours un panneau
            for yy in range(y, y + h):
                for xx in range(x, x + w):
                    t[yy][xx] = kind if r.random() < .3 else WALL      # surtout des obstacles debout (arbres, rochers), un peu d'eau
    spawns = []
    if boss:
        spawns = [(PX_W / 2, 52)]
    elif depth > 0:
        n = min(1 + depth // 3, 6)
        if depth % 4 == 2:
            n = min(n + 2, 8)
        tries = 0
        while len(spawns) < n and tries < 200:
            tries += 1
            tx, ty = r.randint(2, GW - 3), r.randint(2, GH - 3)
            if t[ty][tx] == FLOOR and abs(tx - GW / 2) + abs(ty - GH / 2) > 3:
                spawns.append((tx * TILE + 8, ty * TILE + 8))
    hearts = []
    if depth > 0 and not boss and r.random() < .14:      # de temps en temps, un cœur posé là
        for _ in range(40):
            tx, ty = r.randint(2, GW - 3), r.randint(2, GH - 3)
            if t[ty][tx] == FLOOR:
                hearts.append((tx * TILE + 8, ty * TILE + 8))
                break
    chest = None
    if depth > 0 and not boss and (depth % 5 == 3 or r.random() < .20):      # un coffre à relique : garanti aux panneaux 3, 8, 13..., sinon 20 %
        for _ in range(40):
            tx, ty = r.randint(2, GW - 3), r.randint(2, GH - 3)
            if t[ty][tx] == FLOOR and abs(tx - GW / 2) + abs(ty - GH / 2) > 3:
                chest = (tx * TILE + 8, ty * TILE + 8)
                break
    return Room(rx, ry, t, spawns, boss, biome, hearts, chest, arena=bool(spawns) and not boss and depth % 4 == 2)


@dataclass
class Enemy:
    x: float
    y: float
    hp: int
    boss: bool = False
    w: int = 12
    state: str = "idle"
    t: float = 0.0
    vx: float = 0.0
    vy: float = 0.0
    kx: float = 0.0
    ky: float = 0.0
    stun: float = 0.0
    hit_swing: int = -1
    dir: tuple[float, float] = (0.0, 0.0)
    kind: int = 0                          # apparence (esprit, gélatine, squelette, chauve-souris) : purement visuel

    @property
    def rect(self):
        return (self.x - self.w / 2, self.y - self.w / 2, self.w, self.w)


@dataclass
class Pickup:
    x: float
    y: float
    kind: str = "heart"
    ttl: float = -1.0                      # < 0 : ne disparaît pas

    @property
    def rect(self):
        return (self.x - 5, self.y - 5, 10, 10)


RELICS = {   # nom : (effet, description)
    "lame": "Lame ancienne : +1 dégât",
    "bottes": "Bottes usées : +10 % de vitesse",
    "coeur": "Cœur de pierre : +1 cœur max, soin complet",
    "sablier": "Sablier brisé : esquive 20 % plus rapide à revenir",
    "fiole": "Fiole d'étoile : +1 charge de magie",
}
MAGIC_SPEED, MAGIC_LIFE = 170.0, 1.1


@dataclass
class Bolt:
    x: float
    y: float
    vx: float
    vy: float
    life: float = MAGIC_LIFE

    @property
    def rect(self):
        return (self.x - 4, self.y - 4, 8, 8)


@dataclass
class Player:
    x: float = PX_W / 2
    y: float = PX_H / 2
    w: int = 10
    hp: int = 6
    max_hp: int = 6
    face: tuple[int, int] = (0, 1)
    attack_t: float = 0.0
    swing: int = 0
    dash_t: float = 0.0
    dash_cd: float = 0.0
    inv: float = 0.0
    kx: float = 0.0
    ky: float = 0.0
    speed: float = 78.0
    damage: int = 1
    mana: float = 2.0
    max_mana: int = 2
    dash_k: float = 1.0
    relics: list[str] = field(default_factory=list)

    @property
    def rect(self):
        return (self.x - self.w / 2, self.y - self.w / 2, self.w, self.w)

    def sword_rect(self):
        fx, fy = self.face
        cx, cy = self.x + fx * 14, self.y + fy * 14
        return (cx - 9, cy - 9, 18, 18)


WINDUP, WINDUP_BOSS, LOCK = .55, .5, .55
ATTACK_T, ACTIVE_FROM, ACTIVE_TO = .30, .22, .08   # temps restant : le coup touche entre 0,22 s et 0,08 s avant la fin
DASH_T, DASH_CD, DASH_SPEED = .14, .55, 230.0


class World:
    def __init__(self, seed: int = 1, perks: dict | None = None):
        self.seed = seed
        self.bosses = 0
        self.souls = 0                     # Souvenirs gagnés en combattant : c'est ce qui rend un combat plus rentable qu'un détour
        self.cleared: set[tuple[int, int]] = set()
        self.player = Player()
        self.rooms: dict[tuple[int, int], tuple[Room, list[Enemy], list[Pickup]]] = {}
        self.kills = 0
        self.bolts: list[Bolt] = []
        self.last_relic = ""
        self.dry = 0                       # morts d'ennemis depuis le dernier cœur : au bout de 4, le suivant en laisse un
        self.pos = (0, 0)
        self.depth = 0                     # panneaux découverts depuis le départ
        self.time = 0.0
        self.dead = False
        self.events: list[str] = []        # pour le rendu et le son : "hit", "kill", "hurt", "room"...
        self._enter(0, 0, new=True)
        if perks:
            from .meta import apply
            apply(self, perks)

    # ---- panneaux
    @property
    def room(self) -> Room:
        return self.rooms[self.pos][0]

    @property
    def enemies(self) -> list[Enemy]:
        return self.rooms[self.pos][1]

    @property
    def pickups(self) -> list[Pickup]:
        return self.rooms[self.pos][2]

    @property
    def locked(self) -> bool:
        return (self.room.boss and any(e.boss for e in self.enemies)) or (self.room.arena and bool(self.enemies))

    def _enter(self, rx: int, ry: int, new: bool = False) -> None:
        self.pos = (rx, ry)
        if (rx, ry) not in self.rooms:
            if not new:
                self.depth += 1
            room = gen_room(self.seed, rx, ry, self.depth)
            hp = 2 + self.depth // 4
            foes = [Enemy(x, y, hp * (9 if room.boss else 1), boss=room.boss, w=28 if room.boss else 12) for x, y in room.spawns]
            picks = [Pickup(x, y) for x, y in room.hearts]
            if room.chest:
                picks.append(Pickup(room.chest[0], room.chest[1], kind="chest"))
            for i, f in enumerate(foes):
                f.kind = (rx * 7 + ry * 13 + i) % 4
            self.rooms[(rx, ry)] = (room, foes, picks)
            self.events.append("room")

    # ---- mouvement
    def _move(self, e, dx: float, dy: float) -> None:
        room = self.room
        for ax, d in ((0, dx), (1, dy)):
            if not d:
                continue
            if ax == 0:
                e.x += d
            else:
                e.y += d
            x0, y0, w, h = e.rect
            for ty in range(int(y0 // TILE), int((y0 + h) // TILE) + 1):
                for tx in range(int(x0 // TILE), int((x0 + w) // TILE) + 1):
                    if room.solid(tx, ty):
                        if ax == 0:
                            e.x = (tx * TILE - w / 2 - .01) if d > 0 else ((tx + 1) * TILE + w / 2 + .01)
                        else:
                            e.y = (ty * TILE - h / 2 - .01) if d > 0 else ((ty + 1) * TILE + h / 2 + .01)
                        x0, y0, w, h = e.rect

    # ---- une image de simulation
    def step(self, inp: Input) -> None:
        if self.dead:
            return
        self.time += DT
        p = self.player
        p.inv = max(0.0, p.inv - DT)
        p.dash_cd = max(0.0, p.dash_cd - DT)
        p.mana = min(p.max_mana, p.mana + .12 * DT)
        mx, my = inp.mx, inp.my
        n = math.hypot(mx, my)
        if n > 1:
            mx, my = mx / n, my / n
        if (mx or my) and p.attack_t <= 0:
            p.face = (int(math.copysign(1, mx)), 0) if abs(mx) > abs(my) else (0, int(math.copysign(1, my)))
        # coup d'épée
        if inp.attack and p.attack_t <= 0 and p.dash_t <= 0:
            p.attack_t = ATTACK_T
            p.swing += 1
            self.events.append("swing")
        if p.attack_t > 0:
            p.attack_t = max(0.0, p.attack_t - DT)
        # magie : un trait de feu dans la direction du regard, coûte une charge
        if inp.magic and p.mana >= 1 and p.dash_t <= 0:
            p.mana -= 1
            self.bolts.append(Bolt(p.x + p.face[0] * 8, p.y + p.face[1] * 8, p.face[0] * MAGIC_SPEED, p.face[1] * MAGIC_SPEED))
            self.events.append("magic")
        self._bolts()
        # esquive
        if inp.dash and p.dash_cd <= 0 and p.dash_t <= 0 and (mx or my):
            p.dash_t, p.dash_cd = DASH_T, DASH_CD * p.dash_k
            p.inv = max(p.inv, DASH_T + .05)
            self._dash = (mx, my)
            self.events.append("dash")
        if p.dash_t > 0:
            p.dash_t = max(0.0, p.dash_t - DT)
            self._move(p, self._dash[0] * DASH_SPEED * DT, self._dash[1] * DASH_SPEED * DT)
        else:
            k = .35 if p.attack_t > 0 else 1.0     # on ralentit pendant le coup : l'engagement a un coût
            self._move(p, mx * p.speed * k * DT, my * p.speed * k * DT)
        if p.kx or p.ky:
            self._move(p, p.kx * DT, p.ky * DT)
            p.kx *= .85
            p.ky *= .85
            if abs(p.kx) < 4 and abs(p.ky) < 4:
                p.kx = p.ky = 0.0
        # le coup touche
        if ACTIVE_TO < p.attack_t < ACTIVE_FROM:
            sr = p.sword_rect()
            for e in self.enemies:
                if e.hit_swing != p.swing and rect_hit(sr, e.rect):
                    e.hit_swing = p.swing
                    e.hp -= p.damage
                    e.stun = .22
                    dx, dy = e.x - p.x, e.y - p.y
                    d = math.hypot(dx, dy) or 1
                    kb = 60 if e.boss else 170
                    e.kx, e.ky = dx / d * kb, dy / d * kb
                    self.events.append("hit")
        self._enemies()
        self._collect()
        self._edges()
        if p.hp <= 0:
            self.dead = True
            self.events.append("death")

    def _enemies(self) -> None:
        p = self.player
        for e in list(self.enemies):
            if e.hp <= 0:
                self.enemies.remove(e)
                self.events.append("boss_down" if e.boss else "kill")
                self._drop(e)
                continue
            if e.stun > 0:
                e.stun -= DT
                self._move(e, e.kx * DT, e.ky * DT)
                e.kx *= .84
                e.ky *= .84
                continue
            dx, dy = p.x - e.x, p.y - e.y
            dist = math.hypot(dx, dy) or 1
            sp = 34 * (1.4 if e.boss else 1.0)
            e.t += DT
            if e.state == "idle":
                if e.t > 1.2 or e.dir == (0.0, 0.0):
                    a = random.Random(int(self.time * 10) + int(e.x)).random() * math.tau
                    e.dir, e.t = (math.cos(a), math.sin(a)), 0.0
                self._move(e, e.dir[0] * sp * .4 * DT, e.dir[1] * sp * .4 * DT)
                if dist < 96:
                    e.state, e.t = "chase", 0.0
            elif e.state == "chase":
                self._move(e, dx / dist * sp * DT, dy / dist * sp * DT)
                if dist < (60 if e.boss else 42):
                    e.state, e.t, e.dir = "windup", 0.0, (dx / dist, dy / dist)
                elif dist > 150:
                    e.state, e.t = "idle", 0.0
            elif e.state == "windup":          # le coup se lit : la visée suit le joueur, puis se verrouille
                wt = WINDUP_BOSS if e.boss else WINDUP
                if e.t < wt * .55:
                    e.dir = (dx / dist, dy / dist)
                if e.t >= wt:
                    e.state, e.t = "lunge", 0.0
            elif e.state == "lunge":
                v = 170 * (1.3 if e.boss else 1.0)
                self._move(e, e.dir[0] * v * DT, e.dir[1] * v * DT)
                if e.t >= .26:
                    e.state, e.t = "recover", 0.0
            elif e.state == "recover" and e.t >= .55:
                e.state, e.t = "chase", 0.0
            if p.inv <= 0 and rect_hit(p.rect, e.rect) and e.state in ("lunge", "chase", "idle", "windup"):
                p.hp -= 2 if e.boss else 1
                p.inv = .9
                d = math.hypot(p.x - e.x, p.y - e.y) or 1
                p.kx, p.ky = (p.x - e.x) / d * 190, (p.y - e.y) / d * 190
                self.events.append("hurt")

    def _bolts(self) -> None:
        p = self.player
        for b in list(self.bolts):
            b.x += b.vx * DT
            b.y += b.vy * DT
            b.life -= DT
            dead = b.life <= 0 or self.room.solid(int(b.x // TILE), int(b.y // TILE)) or not (0 <= b.x < PX_W and 0 <= b.y < PX_H)
            for e in self.enemies:
                if not dead and rect_hit(b.rect, e.rect):
                    e.hp -= p.damage + 1
                    e.stun = .22
                    d = math.hypot(b.vx, b.vy) or 1
                    e.kx, e.ky = b.vx / d * 90, b.vy / d * 90
                    self.events.append("hit")
                    dead = True
            if dead:
                self.bolts.remove(b)

    def _relic(self, boss: bool = False) -> str:
        r = random.Random(self.seed * 17 + len(self.player.relics) * 101 + self.kills)
        pool = [k for k in RELICS if k not in self.player.relics] or list(RELICS)
        k = r.choice(pool)
        p = self.player
        p.relics.append(k)
        if k == "lame":
            p.damage += 1
        elif k == "bottes":
            p.speed *= 1.1
        elif k == "coeur":
            p.max_hp += 2
            p.hp = p.max_hp
        elif k == "sablier":
            p.dash_k *= .8
        elif k == "fiole":
            p.max_mana += 1
            p.mana = p.max_mana
        self.last_relic = k
        self.events.append("relic")
        return k

    def _drop(self, e: Enemy) -> None:
        """Un ennemi vaincu laisse parfois un cœur ; un Gardien en laisse deux. Au bout de 4 morts sans cœur, le suivant en laisse un."""
        self.kills += 1
        self.bosses += e.boss
        self.souls += 25 if e.boss else 3 + self.depth // 4
        if self.room.arena and not self.enemies and self.pos not in self.cleared:
            self.cleared.add(self.pos)
            self.pickups.append(Pickup(PX_W / 2, PX_H / 2, kind="chest"))
            self.pickups.append(Pickup(PX_W / 2 - 14, PX_H / 2 + 6))
            self.events.append("clear")
        self.player.mana = min(self.player.max_mana, self.player.mana + .35)   # frapper recharge un peu la magie
        r = random.Random(self.seed * 31 + self.kills)
        if e.boss:
            self.pickups.append(Pickup(e.x - 12, e.y))
            self.pickups.append(Pickup(e.x + 12, e.y))
            self.pickups.append(Pickup(e.x, e.y + 14, kind="chest"))      # un Gardien laisse aussi une relique
            self.events.append("drop")
            return
        self.dry += 1
        if r.random() < .22 or self.dry >= 4:
            self.dry = 0
            self.pickups.append(Pickup(e.x, e.y, ttl=14.0))
            self.events.append("drop")

    def _collect(self) -> None:
        p = self.player
        for k in list(self.pickups):
            if k.ttl > 0:
                k.ttl -= DT
                if k.ttl <= 0:
                    self.pickups.remove(k)
                    continue
            if k.kind == "chest" and rect_hit(p.rect, k.rect):
                self.pickups.remove(k)
                self._relic()
            elif k.kind == "heart" and p.hp < p.max_hp and rect_hit(p.rect, k.rect):
                p.hp = min(p.max_hp, p.hp + 2)
                self.pickups.remove(k)
                self.events.append("heal")

    def _edges(self) -> None:
        p = self.player
        rx, ry = self.pos
        nx = ny = 0
        if p.x < 0:
            nx = -1
        elif p.x >= PX_W:
            nx = 1
        if p.y < 0:
            ny = -1
        elif p.y >= PX_H:
            ny = 1
        if not (nx or ny):
            return
        if self.locked:                    # un Gardien ferme le panneau
            p.x = min(max(p.x, 1), PX_W - 1)
            p.y = min(max(p.y, 1), PX_H - 1)
            return
        if nx:
            p.x = PX_W - 4 if nx < 0 else 4
        if ny:
            p.y = PX_H - 4 if ny < 0 else 4
        self.bolts.clear()
        self._enter(rx + nx, ry + ny)
        p.attack_t = 0.0
