"""Boucle de jeu pygame : pas fixe de 60 Hz. Le monde est simulé en 256 x 224 ; le rendu se fait en double résolution
(512 x 448) pour que les sprites aient deux fois plus de détails, puis la fenêtre agrandit au plus proche voisin."""
from __future__ import annotations

import json
import math
import os
import time
from pathlib import Path

import pygame

from . import meta
from .controls import Controls
from .sim import RELICS, GH, GW, LOCK, PX_H, PX_W, TILE, WALL, WINDUP, WINDUP_BOSS, DT, Input, World

SAVE = Path(os.environ.get("ERRANCE_SAVE", Path(__file__).resolve().parent.parent / "save.json"))
Z = 2                                          # facteur de rendu : 1 unité du monde = Z pixels d'écran de jeu
WIN = int(os.environ.get("ERRANCE_SCALE", "2"))
SPRITES = Path(__file__).resolve().parent.parent / "assets" / "sprites"
AUDIO = Path(__file__).resolve().parent.parent / "assets" / "audio"
BIOMES = [  # sol, mur, eau : palette provisoire, remplacée par les vraies tuiles
    ((58, 84, 62), (34, 48, 40), (40, 70, 96)),
    ((70, 82, 58), (46, 52, 36), (36, 78, 104)),
    ((94, 84, 66), (62, 52, 42), (50, 70, 90)),
    ((66, 70, 86), (38, 40, 56), (34, 60, 98)),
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

    def get(self, *keys):
        for k in keys:
            if k in self.spr:
                return self.spr[k]
        return None

    def hero_image(self, p, t):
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

    def foe_image(self, e, t):
        base = "boss" if e.boss else "enemy"
        if e.state in ("chase", "idle", "recover"):
            step = int(t * 6) % 4
            return self.get(base + ("_w1" if step == 1 else "_w2" if step == 3 else ""), base)
        return self.get(base)

    # ---- rendu
    def draw(self) -> None:
        w, low, c = self.world, self.low, self.canvas
        room = w.room
        floor, wall, water = BIOMES[room.biome]
        low.fill(floor)
        for y in range(GH):
            for x in range(GW):
                t = room.tiles[y][x]
                if t:
                    pygame.draw.rect(low, wall if t == WALL else water, (x * TILE, y * TILE, TILE, TILE))
                    if t == WALL:
                        pygame.draw.rect(low, tuple(min(255, v + 14) for v in wall), (x * TILE, y * TILE, TILE, 3))
        pygame.transform.scale(low, (PX_W * Z, PX_H * Z), c)
        for k in (q for q in w.pickups if q.kind == "heart"):                 # cœurs à ramasser (clignotent avant de disparaître)
            if k.ttl < 0 or k.ttl > 4 or int(w.time * 8) % 2:
                bob = math.sin(w.time * 5 + k.x) * 1.5
                if "heart" in self.spr:
                    self.blit_sprite(self.spr["heart"], k.x, k.y + bob, 7)
                else:
                    pygame.draw.rect(c, (235, 80, 100), (int((k.x - 4) * Z), int((k.y - 4 + bob) * Z), 8 * Z, 7 * Z))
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
        for e in sorted(w.enemies, key=lambda q: q.y):
            img = self.foe_image(e, w.time)
            flash = (255, 255, 255) if e.stun > 0 else (120, 0, 0) if e.state == "windup" and int(e.t * 20) % 2 else None
            if img is not None:
                self.blit_sprite(img, e.x, e.y, e.w / 2 + (4 if e.boss else 2), flip=e.x > p.x, flash=flash)
            else:
                col = (150, 60, 160) if e.boss else (190, 70, 70)
                pygame.draw.rect(c, (255, 255, 255) if e.stun > 0 else col, (int((e.x - e.w / 2) * Z), int((e.y - e.w / 2) * Z), e.w * Z, e.w * Z))
        if not (p.inv > 0 and p.dash_t <= 0 and int(w.time * 20) % 2):   # clignote après un coup reçu, pas pendant la roulade
            img, flip, ang = self.hero_image(p, w.time)
            if img is not None:
                bob = -1 if self.moving and int(w.time * 9) % 2 and p.dash_t <= 0 and p.attack_t <= 0 else 0
                self.blit_sprite(img, p.x, p.y + bob, 7 if not ang else 4, flip=flip, angle=ang)
            else:
                pygame.draw.rect(c, (120, 200, 230), (int((p.x - p.w / 2) * Z), int((p.y - p.w / 2) * Z), p.w * Z, p.w * Z))
        if 0 < p.attack_t < .22:            # arc du coup d'épée
            sr = p.sword_rect()
            cx, cy = (sr[0] + sr[2] / 2) * Z, (sr[1] + sr[3] / 2) * Z
            pygame.draw.circle(c, (255, 245, 200), (int(cx), int(cy)), 11 * Z, 2)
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
