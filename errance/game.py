"""Boucle de jeu pygame : pas fixe de 60 Hz, rendu en 256 x 224 agrandi au plus proche voisin."""
from __future__ import annotations

import json
import os
import time
from pathlib import Path

import pygame

from . import meta
from .controls import Controls
import math

from .sim import RELICS, GH, GW, LOCK, PX_H, PX_W, TILE, WALL, WATER, WINDUP, WINDUP_BOSS, DT, Input, World

SAVE = Path(os.environ.get("ERRANCE_SAVE", Path(__file__).resolve().parent.parent / "save.json"))
SCALE = 3
SPRITES = Path(__file__).resolve().parent.parent / "assets" / "sprites"
AUDIO = Path(__file__).resolve().parent.parent / "assets" / "audio"
BIOMES = [  # sol, mur, eau : palette provisoire, remplacée par les vrais tuiles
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
        self.screen = pygame.display.set_mode((PX_W * SCALE, PX_H * SCALE))
        self.canvas = pygame.Surface((PX_W, PX_H))
        self.font = pygame.font.Font(None, 14)
        self.big = pygame.font.Font(None, 28)
        self.clock = pygame.time.Clock()
        self.track = None
        self.spr: dict[str, pygame.Surface] = {}
        for f in SPRITES.glob("*.png"):
            self.spr[f.stem] = pygame.image.load(str(f)).convert_alpha()
        self.walk: dict[str, list[pygame.Surface]] = {}
        for k, sheet in self.spr.items():
            if k.endswith("_walk"):
                n = sheet.get_height()
                self.walk[k[:-5]] = [sheet.subsurface((i * n, 0, n, n)) for i in range(4)]
        self.last_pos = (0.0, 0.0)
        self.moving = False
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
        self.flash = 0.0
        self.shake = 0.0
        self.banner_t = 0.0
        self.banner_ev: list[str] = []

    # ---- rendu
    def blit_sprite(self, img, x: float, y: float, foot: float, flip: bool = False, flash=None) -> None:
        """Pose un sprite centré en x, les pieds à y + foot."""
        if flip:
            img = pygame.transform.flip(img, True, False)
        if flash:
            img = img.copy()
            img.fill(flash, special_flags=pygame.BLEND_RGB_ADD)
        self.canvas.blit(img, (int(x - img.get_width() / 2), int(y + foot - img.get_height())))

    def hero_frame(self, p, t):
        side = p.face[0] != 0
        key = "hero_e" if side else "hero_s" if p.face[1] >= 0 else "hero_n"
        key = key if key in self.spr else "hero_s"
        if key not in self.spr:
            return None, False
        img = self.walk[key][int(t * 9) % 4] if self.moving and key in self.walk else self.spr[key]
        return img, side and p.face[0] < 0
    def draw(self) -> None:
        w, c = self.world, self.canvas
        room = w.room
        floor, wall, water = BIOMES[room.biome]
        c.fill(floor)
        for y in range(GH):
            for x in range(GW):
                t = room.tiles[y][x]
                if t:
                    pygame.draw.rect(c, wall if t == WALL else water, (x * TILE, y * TILE, TILE, TILE))
                    if t == WALL:
                        pygame.draw.rect(c, tuple(min(255, v + 14) for v in wall), (x * TILE, y * TILE, TILE, 3))
        for k in (q for q in w.pickups if q.kind == "heart"):                 # cœurs à ramasser (clignotent avant de disparaître)
            if k.ttl < 0 or k.ttl > 4 or int(w.time * 8) % 2:
                bob = int(math.sin(w.time * 5 + k.x) * 1.5)
                pygame.draw.rect(c, (235, 80, 100), (int(k.x - 4), int(k.y - 4 + bob), 8, 7))
                pygame.draw.rect(c, (255, 200, 210), (int(k.x - 3), int(k.y - 3 + bob), 2, 2))
        for k in w.pickups:
            if k.kind == "chest" and "chest" in self.spr:
                self.blit_sprite(self.spr["chest"], k.x, k.y, 8)
            elif k.kind == "chest":
                pygame.draw.rect(c, (120, 80, 40), (int(k.x - 7), int(k.y - 5), 14, 10))
                pygame.draw.rect(c, (240, 200, 90), (int(k.x - 7), int(k.y - 5), 14, 3))
                pygame.draw.rect(c, (240, 200, 90), (int(k.x - 1), int(k.y - 1), 3, 4))
        for b in w.bolts:
            pygame.draw.rect(c, (255, 150, 60), (int(b.x - 4), int(b.y - 4), 8, 8))
            pygame.draw.rect(c, (255, 240, 170), (int(b.x - 2), int(b.y - 2), 4, 4))
        for e in w.enemies:
            if e.state == "windup":         # télégraphe : trajectoire de la charge, rouge quand la visée est verrouillée
                wt = WINDUP_BOSS if e.boss else WINDUP
                locked = e.t >= wt * LOCK
                ln = 54 if e.boss else 42
                col_l = (255, 70, 60) if locked else (255, 210, 110)
                pygame.draw.line(c, col_l, (int(e.x), int(e.y)), (int(e.x + e.dir[0] * ln), int(e.y + e.dir[1] * ln)), 2 if locked else 1)
            col = (150, 60, 160) if e.boss else (190, 70, 70)
            if e.state == "windup" and int(e.t * 20) % 2:
                col = (255, 230, 120)
            if e.stun > 0:
                col = (255, 255, 255)
            sk = "boss" if e.boss else "enemy"
            if sk in self.spr:
                img = self.walk[sk][int(w.time * 6) % 4] if e.state in ("chase", "idle") and sk in self.walk else self.spr[sk]
                flash = (255, 255, 255) if e.stun > 0 else (120, 0, 0) if e.state == "windup" and int(e.t * 20) % 2 else None
                self.blit_sprite(img, e.x, e.y, e.w / 2 + (4 if e.boss else 2), flip=e.x > w.player.x, flash=flash)
            else:
                pygame.draw.rect(c, col, (int(e.x - e.w / 2), int(e.y - e.w / 2), e.w, e.w))
            if e.state == "windup":         # le point d'exclamation au-dessus de l'ennemi : il va attaquer
                bx, by = int(e.x), int(e.y - e.w / 2 - (14 if e.boss else 11))
                pygame.draw.rect(c, (255, 70, 60) if e.t >= (WINDUP_BOSS if e.boss else WINDUP) * LOCK else (255, 220, 110), (bx - 1, by - 5, 3, 6))
                pygame.draw.rect(c, (255, 70, 60) if e.t >= (WINDUP_BOSS if e.boss else WINDUP) * LOCK else (255, 220, 110), (bx - 1, by + 2, 3, 2))
            if e.boss:
                pygame.draw.rect(c, (30, 20, 40), (60, 8, 136, 5))
                pygame.draw.rect(c, (190, 80, 200), (61, 9, int(134 * max(0, e.hp) / (18 * (2 + w.depth // 4) // 2 or 1)), 3))
        p = w.player
        self.moving = abs(p.x - self.last_pos[0]) + abs(p.y - self.last_pos[1]) > .05
        self.last_pos = (p.x, p.y)
        if not (p.inv > 0 and int(w.time * 20) % 2):
            img, flip = self.hero_frame(p, w.time)
            if img is not None:
                self.blit_sprite(img, p.x, p.y, 7, flip=flip)
            else:
                pygame.draw.rect(c, (120, 200, 230), (int(p.x - p.w / 2), int(p.y - p.w / 2), p.w, p.w))
        if p.attack_t > 0:
            sr = p.sword_rect()
            pygame.draw.rect(c, (255, 245, 200) if p.attack_t < .22 else (160, 150, 120), tuple(int(v) for v in sr), 1)
        for i in range(p.max_hp // 2):   # cœurs : 2 points de vie chacun
            full = p.hp - i * 2
            col = (220, 70, 80) if full >= 2 else (150, 70, 80) if full == 1 else (50, 30, 40)
            pygame.draw.rect(c, col, (6 + i * 11, 6, 9, 8))
        for i in range(p.max_mana):          # charges de magie
            f = max(0.0, min(1.0, p.mana - i))
            pygame.draw.rect(c, (30, 40, 70), (6 + i * 9, 18, 7, 7))
            pygame.draw.rect(c, (90, 170, 255), (6 + i * 9, 18 + int(7 * (1 - f)), 7, int(7 * f)))
        self.text(f"Panneau {w.depth}", PX_W - 70, 6)
        if "relic" in self.banner_ev:
            self.banner_t = 3.0
        if self.banner_t > 0 and w.last_relic:
            self.banner_t -= 1 / 60
            self.text(RELICS[w.last_relic], 12, PX_H - 28)
        if w.locked:
            self.text("Un Gardien ferme le passage", 64, PX_H - 14)
        if w.dead:
            s = pygame.Surface((PX_W, PX_H), pygame.SRCALPHA)
            s.fill((8, 8, 16, 200))
            c.blit(s, (0, 0))
            self.text("Le Foyer", 98, 8, big=True)
            self.text(f"Panneau {w.depth}   +{self.gain} Souvenirs   (en réserve : {self.save['fragments']})", 20, 32)
            for i, k in enumerate(meta.ORDER):
                name, desc, _ = meta.PERKS[k]
                lv, pc = meta.level(self.save, k), meta.cost(self.save, k)
                y = 52 + i * 22
                if i == self.sel:
                    pygame.draw.rect(self.canvas, (60, 56, 90), (14, y - 3, 228, 20))
                price = "max" if pc is None else f"{pc}"
                self.text(f"{name}  {'o' * lv}{'.' * (len(meta.PERKS[k][2]) - lv)}", 20, y)
                self.text(desc, 20, y + 9)
                self.text(price, 220, y + 4)
            self.text("Haut/Bas  Frappe: acheter  Esquive: partir", 8, PX_H - 14)
        elif self.paused:
            self.text("Pause", 108, 100, big=True)
        scaled = pygame.transform.scale(c, (PX_W * SCALE, PX_H * SCALE))
        self.screen.blit(scaled, (0, 0))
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
        if "death" in ev:
            self.save["deaths"] += 1
            self.gain = meta.earned(self.world.depth, self.world.kills, self.world.bosses)
            self.save["fragments"] = self.save.get("fragments", 0) + self.gain
            self.sel = 0
            self.save["best_depth"] = max(self.save["best_depth"], self.world.depth)
            store_save(self.save)

    def restart(self) -> None:
        self.save["seed"] += 1
        store_save(self.save)
        self.world = World(self.save["seed"], self.save.get("perks"))
