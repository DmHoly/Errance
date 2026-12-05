"""Boucle de jeu pygame : pas fixe de 60 Hz. Le monde est simulé en 256 x 224 ; le rendu se fait en double résolution
(512 x 448) pour que les sprites aient deux fois plus de détails, puis la fenêtre agrandit au plus proche voisin."""
from __future__ import annotations

import json
import math
import os
import time
from pathlib import Path

import random

import pygame

from . import meta
from .controls import Controls
from .fx import Fx
from .sim import RELICS, GH, GW, LOCK, PX_H, PX_W, TILE, WALL, WINDUP, WINDUP_BOSS, DT, Input, World

SAVE = Path(os.environ.get("ERRANCE_SAVE", Path(__file__).resolve().parent.parent / "save.json"))
Z = 2                                          # facteur de rendu : 1 unité du monde = Z pixels d'écran de jeu
WIN = int(os.environ.get("ERRANCE_SCALE", "2"))
TILES = Path(__file__).resolve().parent.parent / "assets" / "tiles"
AMBIENT = [(238, 234, 218), (246, 238, 216), (242, 228, 206), (212, 222, 238)]   # étalonnage par biome : forêt, prairie, ruines, marais
SPRITES = Path(__file__).resolve().parent.parent / "assets" / "sprites"
AUDIO = Path(__file__).resolve().parent.parent / "assets" / "audio"
BIOMES = [  # sol, mur, eau : forêt, prairie, ruines sèches, marais bleuté
    ((72, 118, 64), (96, 88, 84), (44, 92, 138)),
    ((100, 120, 62), (92, 92, 78), (40, 100, 140)),
    ((128, 108, 74), (112, 94, 76), (52, 88, 120)),
    ((84, 100, 128), (84, 88, 108), (36, 82, 134)),
]


def load_save() -> dict:
    try:
        return json.loads(SAVE.read_text())
    except Exception:
        return {"deaths": 0, "best_depth": 0, "seed": 1, "fragments": 0, "perks": {}}


def store_save(d: dict) -> None:
    SAVE.write_text(json.dumps(d))


class Game:
    def __init__(self, headless: bool = False) -> None:
        pygame.init()
        pygame.display.set_caption("Errance")
        self.screen = pygame.display.set_mode((PX_W * Z * WIN, PX_H * Z * WIN))
        self.low = pygame.Surface((PX_W, PX_H))                 # décor en basse résolution (agrandi ensuite)
        self.canvas = pygame.Surface((PX_W * Z, PX_H * Z))      # tout le reste en double résolution
        self.font = pygame.font.Font(None, 22)
        self.big = pygame.font.Font(None, 40)
        self.clock = pygame.time.Clock()
        self.track = None
        self.spr: dict[str, pygame.Surface] = {}
        for f in SPRITES.glob("*.png"):
            self.spr[f.stem] = pygame.image.load(str(f)).convert_alpha()
        self.sheets: dict[str, tuple[pygame.Surface, dict]] = {}
        self.tex: dict[str, pygame.Surface] = {}
        for nm in ("grass_forest", "grass_meadow", "ruins", "marsh", "path"):
            try:
                self.tex[nm] = pygame.image.load(str(TILES / f"{nm}.png")).convert()
            except Exception:
                pass
        self.props_sheet = None
        try:
            self.props_sheet = (pygame.image.load(str(SPRITES / "props.png")).convert_alpha(), json.loads((SPRITES / "props.json").read_text()))
        except Exception:
            pass
        for nm in ("hero", "enemy"):
            try:
                self.sheets[nm] = (pygame.image.load(str(SPRITES / f"{nm}.png")).convert_alpha(), json.loads((SPRITES / f"{nm}.json").read_text()))
            except Exception:
                pass
        self.sheet4: dict[str, pygame.Surface] = {}      # feuilles 4x4 de 32 px : lignes bas, gauche, droite, haut
        for nm in ("hero", "spirit", "slime", "skeleton", "bat", "boss"):
            f = SPRITES / f"{nm}.png"
            if f.exists():
                self.sheet4[nm] = pygame.image.load(str(f)).convert_alpha()
        self.kinds = [k for k in ("spirit", "slime", "skeleton", "bat") if k in self.sheet4]
        self.hop = 0.0
        self.fx = Fx(PX_W * Z, PX_H * Z)
        self.fx.enabled = os.environ.get("ERRANCE_FX", "1") != "0"
        self.ground: dict = {}
        self.last_pos = (0.0, 0.0)
        self.moving = False
        self.cast_t = 0.0
        self.hdir = 1
        self.mute = os.environ.get("ERRANCE_MUTE") == "1"
        try:
            pygame.mixer.init()
            pygame.mixer.music.set_volume(.5)
        except Exception:
            self.mute = True
        self.controls = Controls()
        self.save = load_save()
        self.world = World(self.save["seed"], self.save.get("perks"))
        self.gain = 0
        self.sel = 0
        self._my = 0
        self.paused = False
        self.banner_t = 0.0
        self.banner_ev: list[str] = []

    # ---- sprites
    def blit_sprite(self, img, x: float, y: float, foot: float, flip: bool = False, flash=None, angle: float = 0.0) -> None:
        """Pose un sprite centré en x, le bas de l'image à y + foot (coordonnées du monde)."""
        if flip:
            img = pygame.transform.flip(img, True, False)
        if angle:
            img = pygame.transform.rotate(img, angle)
        if flash:
            img = img.copy()
            img.fill(flash, special_flags=pygame.BLEND_RGB_ADD)
        self.canvas.blit(img, (int(x * Z - img.get_width() / 2), int((y + foot) * Z - img.get_height())))

    def cell(self, name: str, anim: str, idx: int, row: int = 0):
        sh, meta = self.sheets[name]
        a = meta["anims"][anim]
        w, h = meta["cell"]
        return sh.subsurface(((a["start"] + idx % a["n"]) * w, row * h, w, h))

    def get(self, *keys):
        for k in keys:
            if k in self.spr:
                return self.spr[k]
        return None

    def cell4(self, name: str, row: int, col: int, scale: int = 1):
        img = self.sheet4[name].subsurface((col * 32, row * 32, 32, 32))
        return pygame.transform.scale(img, (32 * scale, 32 * scale)) if scale > 1 else img

    def hero_new(self, p, t):
        """Image du héros depuis la feuille : marche 3 images par direction, saut pour l'esquive, bras levés pour le sort, couché à la mort."""
        fx_, fy_ = p.face
        row = 0 if fy_ > 0 else 3 if fy_ < 0 else 1 if fx_ < 0 else 2
        if fx_:
            self.hdir = fx_
        self.hop = 0.0
        if p.hp <= 0:
            return self.cell4("hero", 3, 3)
        if p.dash_t > 0:
            prog = 1 - p.dash_t / .14
            self.hop = math.sin(prog * math.pi) * 5
            return self.cell4("hero", 1 if self.hdir < 0 else 2, 3)
        if self.cast_t > 0:
            return self.cell4("hero", 0, 3)
        if p.attack_t > 0:
            return self.cell4("hero", row, 0)
        return self.cell4("hero", row, [0, 1, 2, 1][int(t * 10) % 4] if self.moving else 1)

    def foe_new(self, e, t, p):
        kind = "boss" if e.boss else self.kinds[e.kind % len(self.kinds)]
        dx, dy = p.x - e.x, p.y - e.y
        row = (0 if dy > 0 else 3) if abs(dy) > abs(dx) else (1 if dx < 0 else 2)
        sc = 3 if e.boss else 1                      # le Gardien : même feuille, agrandie au plus proche voisin
        if e.state == "windup":
            return self.cell4(kind, 0, 3, sc)
        if e.state == "lunge":
            return self.cell4(kind, row, 2, sc)
        return self.cell4(kind, row, [0, 1, 2, 1][int(t * 8) % 4], sc)

    def hero_image(self, p, t):
        if "hero" in self.sheet4:
            return self.hero_new(p, t), False, 0
        """Choisit l'image du héros : roulade, coup, sort, marche (4 temps) ou repos. Retourne (image, retourner, angle)."""
        if p.face[0]:
            self.hdir = p.face[0]
        flip = self.hdir < 0
        if p.dash_t > 0:
            prog = 1 - p.dash_t / .14
            base = self.get("hero_roll", "hero_s")
            if base is None:
                return None, flip, 0
            h = int(base.get_height() * (.62 + .38 * abs(math.cos(prog * math.pi))))   # enroulé au milieu de la roulade
            return pygame.transform.scale(base, (base.get_width(), h)), flip, -360 * prog * (1 if self.hdir > 0 else -1)
        if p.attack_t > 0:
            return self.get("hero_attack", "hero_e", "hero_s"), flip, 0
        if self.cast_t > 0:
            return self.get("hero_cast", "hero_e", "hero_s"), flip, 0
        side = p.face[0] != 0
        base = "hero_e" if side else "hero_s" if p.face[1] >= 0 else "hero_n"
        flip = side and p.face[0] < 0
        if self.moving:
            step = int(t * 9) % 4
            fr = base + ("_w1" if step == 1 else "_w2" if step == 3 else "")
            img = self.get(fr, base, "hero_s")
            if base == "hero_n":
                return img, False, 0
            return img, flip, 0
        return self.get(base, "hero_s"), flip, 0

    def hero_cell(self, p, t):
        if p.face[0]:
            self.hdir = p.face[0]
        side = p.face[0] != 0
        row = 2 if side else 0 if p.face[1] >= 0 else 1
        flip = side and p.face[0] < 0
        if p.dash_t > 0:
            if side or True:
                flip = self.hdir < 0
            return self.cell("hero", "roll", int((1 - p.dash_t / .14) * 6), row), flip, 0
        if p.attack_t > 0:
            return self.cell("hero", "attack", min(4, int((1 - p.attack_t / .30) * 5)), row), flip, 0
        if self.cast_t > 0:
            return self.cell("hero", "cast", min(3, int((1 - self.cast_t / .25) * 4)), row), flip, 0
        if self.moving:
            return self.cell("hero", "walk", int(t * 12), row), flip, 0
        return self.cell("hero", "idle", int(t * 2), row), flip, 0

    def foe_image(self, e, t):
        if self.sheet4 and (e.boss and "boss" in self.sheet4 or not e.boss and self.kinds):
            return self.foe_new(e, t, self.world.player)
        if not e.boss and "enemy" in self.sheets:
            if e.state == "windup":
                return self.cell("enemy", "windup", int(t * 14))
            if e.state == "lunge":
                return self.cell("enemy", "lunge", 0)
            return self.cell("enemy", "walk", int(t * 8))
        base = "boss" if e.boss else "enemy"
        if e.state in ("chase", "idle", "recover"):
            step = int(t * 6) % 4
            return self.get(base + ("_w1" if step == 1 else "_w2" if step == 3 else ""), base)
        return self.get(base)

    # ---- décor
    def ground_surface(self, room) -> pygame.Surface:
        """Décor d'un panneau en double résolution, calculé une fois : textures de sol répétées, chemin, ombre sous la ceinture d'arbres."""
        key = (self.world.seed, room.rx, room.ry)
        if key in self.ground:
            return self.ground[key]
        floor, wall, water = BIOMES[room.biome]
        r = random.Random(hash(key) & 0xFFFFFF)
        T = TILE * Z
        s = pygame.Surface((PX_W * Z, PX_H * Z))
        tname = ("grass_forest", "grass_meadow", "ruins", "marsh")[room.biome]
        tx_ = self.tex.get(tname)
        if tx_:
            tw = tx_.get_width()
            ox, oy = r.randrange(tw), r.randrange(tw)
            for yy in range(-oy, PX_H * Z, tw):
                for xx in range(-ox, PX_W * Z, tw):
                    s.blit(tx_, (xx, yy))
        else:
            s.fill(floor)
        path = self.tex.get("path")
        if path:                                               # chemin qui relie les quatre ouvertures
            m = pygame.Surface(s.get_size(), pygame.SRCALPHA)
            pygame.draw.rect(m, (255, 255, 255, 255), (T * 7 - 40, 0, 80, PX_H * Z), border_radius=22)
            pygame.draw.rect(m, (255, 255, 255, 255), (0, T * 7 - 40, PX_W * Z, 80), border_radius=22)
            pt = pygame.Surface(s.get_size())
            for yy in range(0, PX_H * Z, path.get_height()):
                for xx in range(0, PX_W * Z, path.get_width()):
                    pt.blit(path, (xx, yy))
            pt = pt.convert_alpha()
            pt.blit(m, (0, 0), special_flags=pygame.BLEND_RGBA_MULT)
            edge = m.copy()
            s.blit(pt, (0, 0))
        for y in range(GH):
            for x in range(GW):
                t = room.tiles[y][x]
                rect = (x * T, y * T, T, T)
                if t == 2:
                    pygame.draw.rect(s, tuple(max(0, v - 34) for v in water), (rect[0] - 2, rect[1] - 2, T + 4, T + 4), border_radius=12)
                    pygame.draw.rect(s, water, rect, border_radius=10)
                    pygame.draw.rect(s, tuple(min(255, v + 40) for v in water), (rect[0] + 4, rect[1] + 4, T - 8, 5), border_radius=3)
                elif t == WALL and not self.props_sheet:
                    pygame.draw.rect(s, wall, rect)
        shade = pygame.Surface(s.get_size(), pygame.SRCALPHA)      # sous-bois sombre le long des bords
        for k, a_ in ((0, 90), (1, 50), (2, 22)):
            pygame.draw.rect(shade, (10, 14, 20, a_), (k * T, k * T, (PX_W - 2 * k * TILE) * Z, (PX_H - 2 * k * TILE) * Z), T, border_radius=0)
        s.blit(shade, (0, 0))
        self.ground[key] = s
        if len(self.ground) > 40:
            self.ground.pop(next(iter(self.ground)))
        return s

    @staticmethod
    def is_prop(x: int, y: int) -> bool:
        return True

    def room_props(self, room) -> list[tuple[float, float, str]]:
        """Props debout d'un panneau (arbres, rochers, colonnes, torches) : (x, y du pied, nom), choisis selon le biome."""
        key = ("props", self.world.seed, room.rx, room.ry)
        if key in self.ground:
            return self.ground[key]
        out = []
        for y in range(GH):
            for x in range(GW):
                if room.tiles[y][x] != WALL or not self.is_prop(x, y):
                    continue
                r = random.Random(hash((self.world.seed, room.rx, room.ry, x, y)) & 0xFFFFFF)
                q = r.random()
                if room.boss:
                    name = "torch" if (x, y) in ((3, 3), (12, 3), (3, 10), (12, 10)) else f"pillar_{r.randint(0, 1)}"
                elif room.biome == 0:
                    name = f"tree_green_{r.randint(0, 2)}" if q < .6 else f"pine_{r.randint(0, 1)}" if q < .8 else f"bush_{r.randint(0, 2)}"
                elif room.biome == 1:
                    name = f"tree_meadow_{r.randint(0, 2)}" if q < .4 else f"bush_{r.randint(0, 2)}" if q < .7 else f"rock_{r.randint(0, 2)}" if q < .9 else f"tree_autumn_{r.randint(0, 1)}"
                elif room.biome == 2:
                    name = f"rock_{r.randint(0, 2)}" if q < .4 else f"pillar_{r.randint(0, 1)}" if q < .7 else f"dead_{r.randint(0, 1)}" if q < .9 else f"bush_{r.randint(0, 2)}"
                else:
                    name = f"dead_{r.randint(0, 1)}" if q < .4 else f"rock_{r.randint(0, 2)}" if q < .7 else f"pine_{r.randint(0, 1)}" if q < .9 else f"bush_{r.randint(0, 2)}"
                border = x in (0, GW - 1) or y in (0, GH - 1)
                jx, jy = (r.randint(-3, 3), r.randint(-2, 2)) if border else (0, 0)
                if border and not room.boss and name.startswith(("rock", "bush", "torch")) and room.biome in (0, 1):
                    name = f"tree_{'green' if room.biome == 0 else 'meadow'}_{r.randint(0, 2)}" if r.random() < .7 else name
                out.append((x * TILE + TILE / 2 + jx, y * TILE + TILE - 2 + jy, name))
        self.ground[key] = out
        return out

    def prop_image(self, name: str, t: float):
        if not self.props_sheet:
            return None
        sh, meta = self.props_sheet
        if name == "torch":
            name = f"torch_{int(t * 8) % 4}"
        x, y = meta["items"][name]
        return sh.subsurface((x, y, meta["cell"][0], meta["cell"][1]))

    # ---- rendu
    def draw(self) -> None:
        w, low, c = self.world, self.low, self.canvas
        room = w.room
        floor, wall, water = BIOMES[room.biome]
        c.blit(self.ground_surface(room), (0, 0))
        for y in range(GH):                                   # l'eau scintille
            for x in range(GW):
                if room.tiles[y][x] == 2:
                    for k in range(3):
                        wx = x * TILE * Z + int((k * 10 + w.time * 12 + y * 6) % 28)
                        pygame.draw.line(c, (150, 200, 230), (wx, (y * TILE + 4 + k * 4) * Z), (wx + 5, (y * TILE + 4 + k * 4) * Z), 2)
        for k in (q for q in w.pickups if q.kind == "heart"):                 # cœurs à ramasser (clignotent avant de disparaître)
            if k.ttl < 0 or k.ttl > 4 or int(w.time * 8) % 2:
                bob = math.sin(w.time * 5 + k.x) * 1.5
                hx, hy = int(k.x * Z), int((k.y + bob) * Z)
                for ddx in (-5, 5):
                    pygame.draw.circle(c, (22, 16, 34), (hx + ddx, hy - 3), 7)
                pygame.draw.polygon(c, (22, 16, 34), [(hx - 12, hy - 1), (hx + 12, hy - 1), (hx, hy + 13)])
                for ddx in (-5, 5):
                    pygame.draw.circle(c, (226, 56, 78), (hx + ddx, hy - 3), 5)
                pygame.draw.polygon(c, (226, 56, 78), [(hx - 10, hy - 1), (hx + 10, hy - 1), (hx, hy + 11)])
                pygame.draw.circle(c, (255, 190, 200), (hx - 6, hy - 5), 2)
        for k in (q for q in w.pickups if q.kind == "chest"):
            if "chest" in self.spr:
                self.blit_sprite(self.spr["chest"], k.x, k.y, 8)
            else:
                pygame.draw.rect(c, (120, 80, 40), (int((k.x - 7) * Z), int((k.y - 5) * Z), 14 * Z, 10 * Z))
        for b in w.bolts:
            pygame.draw.circle(c, (255, 150, 60), (int(b.x * Z), int(b.y * Z)), 5 * Z)
            pygame.draw.circle(c, (255, 240, 170), (int(b.x * Z), int(b.y * Z)), 2 * Z)
        p = w.player
        self.moving = abs(p.x - self.last_pos[0]) + abs(p.y - self.last_pos[1]) > .05
        self.last_pos = (p.x, p.y)
        self.cast_t = max(0.0, self.cast_t - 1 / 60)
        def shadow(x, y, rw, rh):
            sh = pygame.Surface((rw * Z * 2, rh * Z * 2), pygame.SRCALPHA)
            pygame.draw.ellipse(sh, (0, 0, 0, 90), sh.get_rect())
            c.blit(sh, (x * Z - sh.get_width() / 2, y * Z - sh.get_height() / 2))
        shadow(p.x, p.y + 7, 6, 2)
        for e in w.enemies:
            shadow(e.x, e.y + e.w / 2 + 1, e.w * .55, 2.2 if not e.boss else 4)
        for k in (q for q in w.pickups if q.kind == "chest"):
            shadow(k.x, k.y + 6, 7, 2)
        props = self.room_props(room) if self.props_sheet else []
        torches = []
        for px_, py_, name in props:
            shadow(px_ + 4, py_ - 1, 9 if "pillar" not in name and "torch" not in name else 6, 2.6)
            if name == "torch":
                torches.append((px_ * Z, (py_ - 20) * Z, .85))

        def draw_prop(px_, py_, name):
            img = self.prop_image(name, w.time)
            fx_, fy_ = self.props_sheet[1]["cell"][0], self.props_sheet[1]["foot"]
            c.blit(img, (int(px_ * Z - fx_ / 2), int(py_ * Z - fy_)))

        def draw_foe(e):
            img = self.foe_image(e, w.time)
            flash = (255, 255, 255) if e.stun > 0 else (120, 0, 0) if e.state == "windup" and int(e.t * 20) % 2 else None
            if img is not None:
                new = self.sheet4 and (e.boss and "boss" in self.sheet4 or not e.boss and self.kinds)
                self.blit_sprite(img, e.x, e.y, e.w / 2 + (5 if e.boss else 2) if new else e.w / 2 + (4 if e.boss else 2), flip=(not new) and e.x > p.x, flash=flash)
            else:
                col = (150, 60, 160) if e.boss else (190, 70, 70)
                pygame.draw.rect(c, (255, 255, 255) if e.stun > 0 else col, (int((e.x - e.w / 2) * Z), int((e.y - e.w / 2) * Z), e.w * Z, e.w * Z))

        def draw_hero():
            if p.inv > 0 and p.dash_t <= 0 and int(w.time * 20) % 2:   # clignote après un coup reçu, pas pendant la roulade
                return
            img, flip, ang = self.hero_image(p, w.time)
            if img is not None:
                bob = -1 if self.moving and int(w.time * 9) % 2 and p.dash_t <= 0 and p.attack_t <= 0 else 0
                new = "hero" in self.sheet4
                self.blit_sprite(img, p.x, p.y + bob - (self.hop if new else 0), 8 if new else (9 if "hero" in self.sheets else 7) if not ang else 4, flip=flip, angle=ang)
            else:
                pygame.draw.rect(c, (120, 200, 230), (int((p.x - p.w / 2) * Z), int((p.y - p.w / 2) * Z), p.w * Z, p.w * Z))

        drawables = [(py_, lambda a=px_, b=py_, n=name: draw_prop(a, b, n)) for px_, py_, name in props]
        drawables += [(e.y + e.w / 2, lambda e=e: draw_foe(e)) for e in w.enemies]
        drawables.append((p.y + 7, draw_hero))
        for _, fn in sorted(drawables, key=lambda d: d[0]):          # du fond vers l'avant : les arbres cachent ce qui est derrière
            fn()
        if p.attack_t > 0:                   # coup d'épée : lame qui balaie un arc devant le héros
            prog = 1 - p.attack_t / .30
            base = math.degrees(math.atan2(p.face[1], p.face[0]))
            ang = base - 85 + 170 * prog
            ox, oy = p.x * Z, (p.y - 1) * Z
            for k in range(7):                                  # traînée
                a2 = math.radians(ang - k * 9)
                col = (255 - k * 22, 250 - k * 24, 235 - k * 20)
                pygame.draw.line(c, col, (ox + math.cos(a2) * 8, oy + math.sin(a2) * 8), (ox + math.cos(a2) * 26, oy + math.sin(a2) * 26), 2)
            a1 = math.radians(ang)
            pygame.draw.line(c, (22, 16, 34), (ox + math.cos(a1) * 5, oy + math.sin(a1) * 5), (ox + math.cos(a1) * 29, oy + math.sin(a1) * 29), 6)
            pygame.draw.line(c, (200, 212, 226), (ox + math.cos(a1) * 6, oy + math.sin(a1) * 6), (ox + math.cos(a1) * 28, oy + math.sin(a1) * 28), 3)
            pygame.draw.line(c, (250, 252, 255), (ox + math.cos(a1) * 12, oy + math.sin(a1) * 12), (ox + math.cos(a1) * 27, oy + math.sin(a1) * 27), 1)
        for e in w.enemies:                 # télégraphe : au-dessus des sprites pour rester lisible
            if e.state == "windup":
                wt = WINDUP_BOSS if e.boss else WINDUP
                locked = e.t >= wt * LOCK
                ln = 54 if e.boss else 42
                col = (255, 70, 60) if locked else (255, 210, 110)
                pygame.draw.line(c, col, (int(e.x * Z), int(e.y * Z)), (int((e.x + e.dir[0] * ln) * Z), int((e.y + e.dir[1] * ln) * Z)), 4 if locked else 2)
                bx, by = int(e.x * Z), int((e.y - e.w / 2 - (22 if e.boss else 14)) * Z)
                pygame.draw.rect(c, col, (bx - 3, by - 14, 6, 12))
                pygame.draw.rect(c, col, (bx - 3, by + 2, 6, 5))
            if e.boss:
                pygame.draw.rect(c, (30, 20, 40), (120, 16, 272, 10))
                pygame.draw.rect(c, (190, 80, 200), (122, 18, int(268 * max(0, e.hp) / (18 * (2 + w.depth // 4) // 2 or 1)), 6))
        lights = [(p.x * Z, (p.y - 4) * Z, 1.0)]
        lights += [(k.x * Z, k.y * Z, .35) for k in w.pickups if k.kind == "chest"]
        lights += [(b.x * Z, b.y * Z, .6) for b in w.bolts]
        lights += torches
        self.fx.apply(c, w.time, lights, AMBIENT[room.biome])
        for i in range(p.max_hp // 2):      # cœurs : 2 points de vie chacun
            full = p.hp - i * 2
            col = (220, 70, 80) if full >= 2 else (150, 70, 80) if full == 1 else (50, 30, 40)
            pygame.draw.rect(c, col, (12 + i * 22, 12, 18, 16))
        for i in range(p.max_mana):          # charges de magie
            f = max(0.0, min(1.0, p.mana - i))
            pygame.draw.rect(c, (30, 40, 70), (12 + i * 18, 36, 14, 14))
            pygame.draw.rect(c, (90, 170, 255), (12 + i * 18, 36 + int(14 * (1 - f)), 14, int(14 * f)))
        self.text(f"Panneau {w.depth}", PX_W * Z - 130, 12)
        if "relic" in self.banner_ev:
            self.banner_t = 3.0
        if self.banner_t > 0 and w.last_relic:
            self.banner_t -= 1 / 60
            self.text(RELICS[w.last_relic], 24, PX_H * Z - 56)
        if w.locked:
            self.text("Un Gardien ferme le passage" if w.room.boss else "Le passage est scellé : vaincs-les", 120, PX_H * Z - 30)
        if w.dead:
            s = pygame.Surface((PX_W * Z, PX_H * Z), pygame.SRCALPHA)
            s.fill((8, 8, 16, 215))
            c.blit(s, (0, 0))
            self.text("Le Foyer", 200, 14, big=True)
            self.text(f"Panneau {w.depth}   +{self.gain} Souvenirs   (en réserve : {self.save['fragments']})", 40, 64)
            for i, k in enumerate(meta.ORDER):
                name, desc, _ = meta.PERKS[k]
                lv, pc = meta.level(self.save, k), meta.cost(self.save, k)
                y = 100 + i * 44
                if i == self.sel:
                    pygame.draw.rect(c, (60, 56, 90), (28, y - 6, 456, 40))
                price = "max" if pc is None else f"{pc}"
                self.text(f"{name}  {'o' * lv}{'.' * (len(meta.PERKS[k][2]) - lv)}", 40, y)
                self.text(desc, 40, y + 18)
                self.text(price, 440, y + 8)
            self.text("Haut/Bas  Frappe: acheter  Esquive: partir", 16, PX_H * Z - 28)
        elif self.paused:
            self.text("Pause", 216, 200, big=True)
        pygame.transform.scale(c, (PX_W * Z * WIN, PX_H * Z * WIN), self.screen)
        pygame.display.flip()

    def text(self, s: str, x: int, y: int, big: bool = False) -> None:
        self.canvas.blit((self.big if big else self.font).render(s, False, (240, 232, 210)), (x, y))

    # ---- musique
    def want_track(self) -> str:
        w = self.world
        return "foyer" if w.dead else "gardien" if w.locked else "marche"

    def update_music(self) -> None:
        want = None if self.mute else self.want_track()
        if want == self.track:
            return
        self.track = want
        try:
            if want is None:
                pygame.mixer.music.fadeout(600)
            elif (AUDIO / f"music_{want}.ogg").exists():
                pygame.mixer.music.load(str(AUDIO / f"music_{want}.ogg"))
                pygame.mixer.music.play(-1, fade_ms=1200)
        except Exception:
            self.mute = True

    # ---- boucle
    def run(self, max_frames: int | None = None) -> None:
        acc, last, frames = 0.0, time.perf_counter(), 0
        running = True
        while running:
            for ev in pygame.event.get():
                if ev.type == pygame.QUIT:
                    running = False
                elif ev.type == pygame.KEYDOWN and ev.key == pygame.K_m:
                    self.mute = not self.mute
                    self.track = "?"
                elif ev.type in (pygame.CONTROLLERDEVICEADDED, pygame.JOYDEVICEADDED) and not self.controls.pad:
                    self.controls.connect()
            now = time.perf_counter()
            acc += min(.25, now - last)
            last = now
            while acc >= DT:
                acc -= DT
                inp, pause = self.controls.read()
                if pause and not self.world.dead:
                    self.paused = not self.paused
                if self.world.dead:
                    sy = (inp.my > .5) - (inp.my < -.5)
                    if sy and sy != self._my:
                        self.sel = (self.sel + sy) % len(meta.ORDER)
                    self._my = sy
                    if inp.attack and meta.buy(self.save, meta.ORDER[self.sel]):
                        store_save(self.save)
                    elif inp.dash:
                        self.restart()
                elif not self.paused:
                    self.world.step(inp)
                    self.on_events()
            self.update_music()
            self.draw()
            self.clock.tick(60)
            frames += 1
            if max_frames and frames >= max_frames:
                running = False
        pygame.quit()

    def on_events(self) -> None:
        ev, self.world.events = self.world.events, []
        self.banner_ev = ev
        if "magic" in ev:
            self.cast_t = .25
        if "death" in ev:
            self.save["deaths"] += 1
            self.gain = meta.earned(self.world.depth, self.world.souls, self.world.bosses)
            self.save["fragments"] = self.save.get("fragments", 0) + self.gain
            self.sel = 0
            self.save["best_depth"] = max(self.save["best_depth"], self.world.depth)
            store_save(self.save)

    def restart(self) -> None:
        self.save["seed"] += 1
        store_save(self.save)
        self.world = World(self.save["seed"], self.save.get("perks"))
