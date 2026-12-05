"""Dessine par le code les props debout (arbres, rochers, colonnes, torches...) en pixel art, rangés dans assets/sprites/props.png.

Usage : .venv/bin/python tools/spritelab/props.py"""
from __future__ import annotations

import json
import math
import os
import random
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
import pygame

OUT = Path(__file__).resolve().parent.parent.parent / "assets" / "sprites"
CW, CH = 48, 66          # case de la feuille
FOOT = 62                # ligne du sol dans la case
LINE = (22, 16, 34)


def outline(s):
    sil = pygame.mask.from_surface(s).to_surface(setcolor=LINE, unsetcolor=(0, 0, 0, 0))
    out = pygame.Surface(s.get_size(), pygame.SRCALPHA)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        out.blit(sil, (dx, dy))
    out.blit(s, (0, 0))
    return out


def C(s, c, x, y, r):
    pygame.draw.circle(s, c, (round(x), round(y)), max(1, round(r)))


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c)


def new():
    return pygame.Surface((CW, CH), pygame.SRCALPHA)


def tree(v: int, palette: str = "green") -> pygame.Surface:
    r = random.Random(100 + v)
    s = new()
    cx = CW // 2
    pal = {"green": ((32, 84, 52), (58, 132, 66), (120, 188, 90), (178, 224, 120)),
           "meadow": ((48, 102, 54), (84, 156, 66), (150, 204, 84), (208, 236, 128)),
           "autumn": ((120, 56, 34), (190, 98, 44), (232, 156, 62), (252, 206, 104))}[palette]
    dark, mid, lit, spark = pal
    # tronc et racines
    pygame.draw.rect(s, (112, 74, 46), (cx - 4, FOOT - 22, 8, 22))
    pygame.draw.rect(s, (80, 52, 36), (cx + 1, FOOT - 22, 3, 22))
    pygame.draw.polygon(s, (112, 74, 46), [(cx - 4, FOOT - 4), (cx - 9, FOOT), (cx - 3, FOOT)])
    pygame.draw.polygon(s, (80, 52, 36), [(cx + 4, FOOT - 4), (cx + 9, FOOT), (cx + 3, FOOT)])
    blobs = [(-10, FOOT - 30, 10), (10, FOOT - 30, 10), (0, FOOT - 36, 12), (-7, FOOT - 44, 9), (8, FOOT - 44, 9), (0, FOOT - 50, 8)]
    blobs = [(x + r.randint(-2, 2), y + r.randint(-2, 2), rr + r.randint(-1, 1)) for x, y, rr in blobs]
    for x, y, rr in blobs:
        C(s, dark, cx + x, y, rr)
    for x, y, rr in blobs:
        C(s, mid, cx + x - 2, y - 2, rr - 2)
    for x, y, rr in blobs[2:]:
        C(s, lit, cx + x - 3, y - 4, rr - 5)
    for _ in range(26):                                  # feuilles claires côté lumière
        x, y = cx + r.randint(-14, 4), FOOT - r.randint(32, 56)
        if s.get_at((x, y)).a:
            s.set_at((x, y), spark)
            s.set_at((x + 1, y), spark)
    for _ in range(18):                                  # creux sombres côté ombre
        x, y = cx + r.randint(0, 16), FOOT - r.randint(28, 50)
        if s.get_at((x, y)).a:
            s.set_at((x, y), shade(dark, .7))
    return outline(s)


def pine(v: int) -> pygame.Surface:
    r = random.Random(200 + v)
    s = new()
    cx = CW // 2
    pygame.draw.rect(s, (96, 64, 42), (cx - 2, FOOT - 8, 5, 8))
    for i, (w, y) in enumerate(((17, FOOT - 6), (14, FOOT - 17), (11, FOOT - 28), (8, FOOT - 38), (5, FOOT - 47))):
        pts = [(cx - w, y), (cx + w, y), (cx, y - 15)]
        pygame.draw.polygon(s, (26, 76, 56), pts)
        pygame.draw.polygon(s, (44, 116, 72), [(cx - w, y), (cx + 1, y), (cx, y - 15)])
        pygame.draw.polygon(s, (86, 160, 98), [(cx - w + 3, y - 2), (cx - 2, y - 3), (cx - 1, y - 12)])
        for _ in range(4):
            x = cx + r.randint(-w + 3, w - 3)
            s.set_at((x, y - r.randint(2, 7)), (150, 206, 120))
    return outline(s)


def dead_tree(v: int) -> pygame.Surface:
    r = random.Random(300 + v)
    s = new()
    cx = CW // 2
    col, dk = (104, 88, 84), (66, 56, 62)
    pygame.draw.polygon(s, col, [(cx - 5, FOOT), (cx - 3, FOOT - 30), (cx + 3, FOOT - 30), (cx + 6, FOOT)])
    pygame.draw.polygon(s, dk, [(cx + 1, FOOT), (cx + 1, FOOT - 30), (cx + 3, FOOT - 30), (cx + 6, FOOT)])
    for sgn, y0 in ((-1, 34), (1, 28), (-1, 22)):
        x, y = cx, FOOT - y0
        for k in range(3):
            nx, ny = x + sgn * r.randint(4, 7), y - r.randint(3, 8)
            pygame.draw.line(s, col if k < 2 else dk, (x, y), (nx, ny), 3 - k // 2)
            x, y = nx, ny
    pygame.draw.line(s, col, (cx, FOOT - 30), (cx + r.randint(-3, 3), FOOT - 46), 3)
    for _ in range(6):
        s.set_at((cx + r.randint(-3, 3), FOOT - r.randint(4, 28)), (130, 116, 110))
    return outline(s)


def rock(v: int) -> pygame.Surface:
    r = random.Random(400 + v)
    s = new()
    cx = CW // 2
    w, h = 15 + r.randint(0, 3), 14 + r.randint(0, 3)
    pts = [(cx + math.cos(a) * w * (.8 + r.random() * .25), FOOT - h + math.sin(a) * h * (.8 + r.random() * .25) + h * .35)
           for a in [i / 9 * math.tau for i in range(9)]]
    pygame.draw.polygon(s, (92, 90, 106), pts)
    top = [(x - 1, y - 2) for x, y in pts if y < FOOT - h * .55] + [(cx, FOOT - h * .5)]
    if len(top) > 2:
        pygame.draw.polygon(s, (150, 148, 160), top)
    pygame.draw.polygon(s, (66, 64, 80), [(x, y) for x, y in pts if y > FOOT - h * .35] + [(cx - 2, FOOT - h * .4)])
    for _ in range(6):                                   # mousse
        x, y = cx + r.randint(-w + 3, w - 3), FOOT - r.randint(6, h + 4)
        if s.get_at((x, y)).a:
            s.set_at((x, y), (92, 150, 80))
            s.set_at((x + 1, y), (92, 150, 80))
    return outline(s)


def bush(v: int) -> pygame.Surface:
    r = random.Random(500 + v)
    s = new()
    cx = CW // 2
    for x, y, rr, col in ((-8, 6, 8, (34, 88, 54)), (8, 6, 8, (34, 88, 54)), (0, 12, 9, (34, 88, 54))):
        C(s, col, cx + x, FOOT - y, rr)
    for x, y, rr in ((-8, 8, 6), (8, 8, 6), (0, 14, 7)):
        C(s, (66, 138, 70), cx + x - 1, FOOT - y - 1, rr)
    for x, y in ((-6, 14), (0, 18), (-10, 8)):
        C(s, (132, 200, 100), cx + x, FOOT - y, 3)
    if v % 2:                                            # baies
        for _ in range(5):
            s.set_at((cx + r.randint(-12, 12), FOOT - r.randint(6, 18)), (230, 70, 80))
    return outline(s)


def pillar(v: int) -> pygame.Surface:
    r = random.Random(600 + v)
    s = new()
    cx = CW // 2
    st, lt, dk = (150, 142, 134), (190, 182, 170), (104, 98, 98)
    pygame.draw.rect(s, st, (cx - 10, FOOT - 5, 20, 5))
    pygame.draw.rect(s, dk, (cx + 4, FOOT - 5, 6, 5))
    h = 32 if v % 2 == 0 else 22                           # une colonne brisée sur deux
    pygame.draw.rect(s, st, (cx - 7, FOOT - 5 - h, 14, h))
    pygame.draw.rect(s, lt, (cx - 7, FOOT - 5 - h, 4, h))
    pygame.draw.rect(s, dk, (cx + 3, FOOT - 5 - h, 4, h))
    for x in (cx - 2, cx + 1):
        pygame.draw.line(s, dk, (x, FOOT - 7), (x, FOOT - 5 - h + 2))
    top = FOOT - 5 - h
    if v % 2 == 0:
        pygame.draw.rect(s, st, (cx - 9, top - 4, 18, 5))
        pygame.draw.rect(s, lt, (cx - 9, top - 4, 18, 1))
    else:
        pygame.draw.polygon(s, st, [(cx - 7, top), (cx - 4, top - 4), (cx - 1, top - 1), (cx + 3, top - 5), (cx + 7, top)])
    for _ in range(9):                                    # lierre
        x, y = cx + r.choice((-7, 6)), FOOT - r.randint(8, h + 2)
        s.set_at((x, y), (84, 150, 78))
        s.set_at((x + (1 if x > cx else -1), y), (84, 150, 78))
    return outline(s)


def torch(i: int) -> pygame.Surface:
    s = new()
    cx = CW // 2
    pygame.draw.rect(s, (96, 64, 42), (cx - 2, FOOT - 24, 4, 24))
    pygame.draw.rect(s, (62, 42, 34), (cx + 1, FOOT - 24, 1, 24))
    pygame.draw.rect(s, (70, 70, 84), (cx - 5, FOOT - 28, 10, 5))
    sway = [0, 1, 0, -1][i % 4]
    pygame.draw.ellipse(s, (232, 96, 40), (cx - 5 + sway, FOOT - 42 - (i % 2), 10, 15))
    pygame.draw.ellipse(s, (252, 170, 64), (cx - 3 + sway, FOOT - 39, 6, 11))
    pygame.draw.ellipse(s, (255, 236, 150), (cx - 1 + sway, FOOT - 36, 3, 7))
    return outline(s)


def main() -> None:
    pygame.init()
    items = []
    for v in range(3):
        items.append((f"tree_green_{v}", tree(v, "green")))
    for v in range(3):
        items.append((f"tree_meadow_{v}", tree(v + 3, "meadow")))
    items.append(("tree_autumn_0", tree(7, "autumn")))
    items.append(("tree_autumn_1", tree(8, "autumn")))
    for v in range(2):
        items.append((f"pine_{v}", pine(v)))
        items.append((f"dead_{v}", dead_tree(v)))
        items.append((f"pillar_{v}", pillar(v)))
    for v in range(3):
        items.append((f"rock_{v}", rock(v)))
        items.append((f"bush_{v}", bush(v)))
    for i in range(4):
        items.append((f"torch_{i}", torch(i)))
    cols = 8
    rows = math.ceil(len(items) / cols)
    sheet = pygame.Surface((cols * CW, rows * CH), pygame.SRCALPHA)
    meta = {"cell": [CW, CH], "foot": FOOT, "items": {}}
    for i, (name, im) in enumerate(items):
        x, y = (i % cols) * CW, (i // cols) * CH
        sheet.blit(im, (x, y))
        meta["items"][name] = [x, y]
    OUT.mkdir(parents=True, exist_ok=True)
    pygame.image.save(sheet, str(OUT / "props.png"))
    (OUT / "props.json").write_text(json.dumps(meta))
    print("ok", len(items))


if __name__ == "__main__":
    main()
