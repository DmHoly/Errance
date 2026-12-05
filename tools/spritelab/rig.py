"""Dessine par le code les feuilles d'animation du héros et de l'esprit : pixel art net, chaque image cohérente avec les autres.

Usage : .venv/bin/python tools/spritelab/rig.py   (écrit assets/sprites/hero.png|json et enemy.png|json)
Les images sont des feuilles : une ligne par direction (bas, haut, droite ; la gauche est le miroir de la droite)."""
from __future__ import annotations

import json
import math
import os
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
import pygame

OUT = Path(__file__).resolve().parent.parent.parent / "assets" / "sprites"
W, H, CX, FY = 40, 48, 20, 44
LINE = (22, 16, 34)
CLOAK, CLOAK_D, CLOAK_L = (36, 150, 158), (20, 92, 112), (92, 206, 196)
SKIN, SKIN_D, HAIR = (244, 206, 166), (210, 160, 126), (120, 72, 44)
BELT, BOOT, GOLD, GLOW = (130, 84, 46), (84, 52, 38), (246, 206, 96), (255, 170, 70)
STEEL, STEEL_L = (188, 200, 214), (240, 246, 252)
ANIMS = [("idle", 2, 2), ("walk", 6, 12), ("roll", 6, 18), ("attack", 5, 18), ("cast", 4, 14)]   # nom, images, cadence (i/s)


def R(s, c, x, y, w, h):
    pygame.draw.rect(s, c, (round(x), round(y), w, h))


def P(s, c, pts):
    pygame.draw.polygon(s, c, [(round(a), round(b)) for a, b in pts])


def C(s, c, x, y, r):
    pygame.draw.circle(s, c, (round(x), round(y)), r)


def outline(s: pygame.Surface) -> pygame.Surface:
    """Contour sombre d'un pixel autour de la silhouette."""
    sil = pygame.mask.from_surface(s).to_surface(setcolor=LINE, unsetcolor=(0, 0, 0, 0))
    out = pygame.Surface(s.get_size(), pygame.SRCALPHA)
    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        out.blit(sil, (dx, dy))
    out.blit(s, (0, 0))
    return out


def blade(s, hx, hy, ang, ln=11):
    """Épée : poignée en (hx, hy), lame dans la direction ang (degrés, 0 = droite, 90 = bas)."""
    a = math.radians(ang)
    ex, ey = hx + math.cos(a) * ln, hy + math.sin(a) * ln
    gx, gy = hx + math.cos(a) * 2, hy + math.sin(a) * 2
    pygame.draw.line(s, STEEL, (round(gx), round(gy)), (round(ex), round(ey)), 2)
    pygame.draw.line(s, STEEL_L, (round(gx), round(gy)), (round(ex), round(ey)), 1)
    px, py = -math.sin(a) * 2, math.cos(a) * 2
    pygame.draw.line(s, GOLD, (round(hx + px + math.cos(a) * 2), round(hy + py + math.sin(a) * 2)), (round(hx - px + math.cos(a) * 2), round(hy - py + math.sin(a) * 2)), 1)
    pygame.draw.line(s, BELT, (round(hx), round(hy)), (round(hx - math.cos(a) * 2), round(hy - math.sin(a) * 2)), 1)


def lantern(s, x, y, glow=1.0):
    R(s, GOLD, x - 2, y, 4, 5)
    R(s, GLOW if glow > .5 else GOLD, x - 1, y + 1, 2, 3)
    R(s, BELT, x - 2, y - 1, 4, 1)
    R(s, BELT, x - 2, y + 5, 4, 1)
    pygame.draw.line(s, BELT, (x, y - 1), (x, y - 3), 1)


def hero(d: str, anim: str, i: int, n: int) -> pygame.Surface:
    s = pygame.Surface((W, H), pygame.SRCALPHA)
    ph = i / n
    walk = anim == "walk"
    sw = math.sin(ph * math.tau) if walk else 0.0                     # balancement des jambes
    bob = -(abs(math.sin(ph * math.tau)) * 1.6) if walk else (-1 if (anim == "idle" and i % 2) else 0)
    by = round(bob)
    if anim == "roll":
        return outline(roll(i, n))
    atk = anim == "attack"
    cast = anim == "cast"
    # progression de l'attaque : armement, élan, frappe, suivi, retour
    ang_tab = [-135, -75, 10, 60, 25]
    if d == "e":
        stride = round(sw * 4)
        # cape qui flotte derrière
        flut = round(math.sin(ph * math.tau * 2) * 1.2) if walk else 0
        P(s, CLOAK_D, [(CX - 5, FY - 26 + by), (CX - 12 - flut, FY - 9 + by), (CX - 4, FY - 8 + by)])
        # jambes
        R(s, BOOT, CX - 1 + stride, FY - 8, 4, 8 - max(0, -stride // 2))
        R(s, BOOT, CX - 3 - stride, FY - 8, 4, 8 - max(0, stride // 2))
        P(s, CLOAK, [(CX - 4, FY - 26 + by), (CX + 4, FY - 26 + by), (CX + 5, FY - 8 + by), (CX - 6, FY - 8 + by)])
        P(s, CLOAK_L, [(CX - 4, FY - 25 + by), (CX - 2, FY - 25 + by), (CX - 3, FY - 9 + by), (CX - 5, FY - 9 + by)])
        R(s, BELT, CX - 5, FY - 17 + by, 10, 2)
        R(s, GOLD, CX + 2, FY - 17 + by, 2, 2)
        # tête
        C(s, CLOAK, CX + 0, FY - 31 + by, 8)
        C(s, CLOAK_D, CX - 4, FY - 30 + by, 5)
        R(s, SKIN, CX + 2, FY - 33 + by, 6, 7)
        R(s, HAIR, CX + 2, FY - 34 + by, 6, 2)
        R(s, LINE, CX + 5, FY - 31 + by, 1, 2)
        R(s, SKIN_D, CX + 2, FY - 27 + by, 5, 1)
        # bras avant et épée
        hx, hy = CX + 6, FY - 19 + by
        if atk:
            a = ang_tab[i]
            hx, hy = CX + 5 + (2 if i >= 2 else 0), FY - 21 + by
            R(s, CLOAK_L, CX + 2, FY - 24 + by, 4, 5)
            blade(s, hx, hy, a, 12)
            if i in (2, 3):
                pygame.draw.arc(s, STEEL_L, (CX - 2, FY - 36, 26, 26), math.radians(-70), math.radians(60), 1)
        else:
            R(s, CLOAK_L, CX + 2, FY - 24 + by, 4, 6 + (1 if walk and sw > 0 else 0))
            R(s, SKIN, CX + 5, FY - 19 + by, 2, 2)
            blade(s, hx + 1, hy, 70 + (sw * 12 if walk else 0), 10)
        # lanterne dans la main arrière, ou sort
        if cast:
            hx2, hy2 = CX + 9, FY - 26 + by - (2 if i >= 1 else 0)
            R(s, CLOAK_L, CX + 3, FY - 25 + by, 6, 3)
            orb(s, hx2 + 1, hy2 - 3, i)
        else:
            lantern(s, CX - 8 - round(sw * 1.5), FY - 17 + by + round(abs(sw)))
    else:
        back = d == "n"
        stride = round(sw * 3)
        # jambes
        R(s, BOOT, CX - 5, FY - 8, 4, 8 - max(0, stride)); R(s, BOOT, CX + 1, FY - 8, 4, 8 - max(0, -stride))
        flut = round(math.sin(ph * math.tau * 2) * 1) if walk else 0
        top = FY - 26 + by
        P(s, CLOAK, [(CX - 6, top), (CX + 6, top), (CX + 9 + flut, FY - 8 + by), (CX - 9 - flut, FY - 8 + by)])
        P(s, CLOAK_D, [(CX + 2, top), (CX + 6, top), (CX + 9 + flut, FY - 8 + by), (CX + 3, FY - 8 + by)])
        P(s, CLOAK_L, [(CX - 6, top), (CX - 4, top), (CX - 7 - flut, FY - 8 + by), (CX - 9 - flut, FY - 8 + by)])
        for k in (-4, 0, 4):                                                 # plis du bas de la cape
            R(s, CLOAK_D, CX + k, FY - 12 + by, 1, 4)
        R(s, BELT, CX - 6, FY - 17 + by, 12, 2)
        if not back:
            R(s, GOLD, CX - 1, FY - 17 + by, 2, 2)
        # tête
        C(s, CLOAK, CX, FY - 31 + by, 8)
        if back:
            C(s, CLOAK_D, CX + 2, FY - 30 + by, 6)
            R(s, CLOAK_D, CX - 1, FY - 36 + by, 2, 8)
        else:
            C(s, CLOAK_D, CX, FY - 30 + by, 6)
            R(s, SKIN, CX - 4, FY - 32 + by, 8, 6)
            R(s, HAIR, CX - 4, FY - 33 + by, 8, 2)
            R(s, LINE, CX - 3, FY - 30 + by, 1, 2)
            R(s, LINE, CX + 2, FY - 30 + by, 1, 2)
            R(s, SKIN_D, CX - 3, FY - 27 + by, 6, 1)
        # bras
        sgn = 1 if not back else -1
        army = FY - 24 + by
        R(s, CLOAK_L, CX - 10, army + round(sw * 1.5) * (1 if walk else 0), 4, 8)
        R(s, CLOAK_D, CX + 7, army - round(sw * 1.5) * (1 if walk else 0), 4, 8)
        R(s, SKIN, CX - 10, army + 8 + round(sw * 1.5) * (1 if walk else 0), 3, 2)
        R(s, SKIN, CX + 7, army + 8 - round(sw * 1.5) * (1 if walk else 0), 3, 2)
        base = 90 if not back else -90
        if atk:
            a = [base - 140, base - 85, base - 10, base + 40, base + 15][i] if not back else [base + 140, base + 85, base + 10, base - 40, base - 15][i]
            hx, hy = CX - 8, FY - 19 + by
            blade(s, hx, hy, a, 13)
            if i in (2, 3):
                pygame.draw.arc(s, STEEL_L, (CX - 17, FY - 38, 34, 34), math.radians(base - 110 if not back else base - 60), math.radians(base + 20 if not back else base + 110), 1)
            lantern(s, CX + 9, FY - 15 + by)
        else:
            blade(s, CX - 9, FY - 17 + by, 105 if not back else 80, 9)
            if cast:
                R(s, CLOAK_D, CX + 6, FY - 27 + by, 4, 5)
                orb(s, CX + 10, FY - 31 + by - (2 if i >= 1 else 0), i)
            else:
                lantern(s, CX + 10, FY - 15 + by - round(sw * 1.5) * (1 if walk else 0))
    return outline(s)


def orb(s, x, y, i):
    r = 2 + min(i, 2)
    C(s, (255, 130, 50), x, y, r + 1)
    C(s, GLOW, x, y, r)
    C(s, (255, 240, 180), x, y, max(1, r - 1))
    if i >= 2:
        for dx, dy in ((-4, -3), (4, -2), (0, -5)):
            s.set_at((round(x + dx), round(y + dy)), (255, 210, 120))


def roll(i: int, n: int) -> pygame.Surface:
    s = pygame.Surface((W, H), pygame.SRCALPHA)
    th = i / n * math.tau
    cx, cy = CX, FY - 11
    C(s, CLOAK, cx, cy, 10)
    C(s, CLOAK_D, cx + 2, cy + 3, 7)
    P(s, CLOAK_L, [(cx - 8, cy - 4), (cx - 3, cy - 9), (cx - 5, cy - 3)])
    for r, col, sz in ((8, CLOAK_L, 4), (9, BOOT, 3), (5, GOLD, 2)):       # capuchon, bottes, lanterne qui tournent
        ang = th + (0 if col == CLOAK_L else math.pi if col == BOOT else math.pi / 2)
        C(s, col, cx + math.cos(ang) * r, cy + math.sin(ang) * r, sz // 2 + 1)
    a = th + math.pi * .75
    pygame.draw.line(s, STEEL, (round(cx + math.cos(a) * 5), round(cy + math.sin(a) * 5)), (round(cx + math.cos(a) * 12), round(cy + math.sin(a) * 12)), 1)
    return s


# ---- ennemi : l'esprit moussu
def spirit(anim: str, i: int, n: int) -> pygame.Surface:
    S = 32
    s = pygame.Surface((S, S), pygame.SRCALPHA)
    ph = i / n
    cx, fy = 16, 28
    squash = 0
    shake = 0
    if anim == "walk":
        bob = -round(abs(math.sin(ph * math.tau)) * 2)
    elif anim == "windup":
        bob, squash, shake = 2, 3, (1 if i % 2 else -1)       # il se ramasse et tremble
    elif anim == "lunge":
        bob, squash, shake = -3, -3, 0
    else:
        bob = 0
    x = cx + shake
    top = fy - 17 + bob + squash // 2
    # pattes
    st = round(math.sin(ph * math.tau) * 2) if anim == "walk" else 0
    for dx, lift in ((-6, st), (-2, -st), (2, st), (6, -st)):
        R(s, (40, 72, 56), x + dx - 1, fy - 4 + max(0, -lift // 2), 3, 4 - max(0, -lift // 2))
    # corps
    pygame.draw.ellipse(s, (58, 116, 82), (x - 11, top + 2, 22, 20 - squash))
    pygame.draw.ellipse(s, (88, 156, 104), (x - 9, top + 2, 14, 9))
    pygame.draw.ellipse(s, (36, 78, 62), (x - 10, top + 14 - squash, 20, 7))
    # cornes
    P(s, (214, 60, 56), [(x - 8, top + 4), (x - 13, top - 4), (x - 9, top - 1), (x - 5, top + 3)])
    P(s, (214, 60, 56), [(x + 8, top + 4), (x + 13, top - 4), (x + 9, top - 1), (x + 5, top + 3)])
    P(s, (120, 190, 110), [(x - 2, top + 2), (x, top - 4), (x + 2, top + 2)])       # touffe de feuilles
    # yeux
    eye = (255, 80, 70) if anim in ("windup", "lunge") else (255, 130, 90)
    R(s, (255, 255, 200) if anim == "windup" and i % 2 else eye, x - 6, top + 9, 3, 3)
    R(s, (255, 255, 200) if anim == "windup" and i % 2 else eye, x + 3, top + 9, 3, 3)
    R(s, LINE, x - 5, top + 10, 1, 2)
    R(s, LINE, x + 4, top + 10, 1, 2)
    if anim == "lunge":
        R(s, LINE, x - 3, top + 15, 6, 2)
        R(s, (240, 240, 230), x - 2, top + 15, 1, 1)
        R(s, (240, 240, 230), x + 1, top + 15, 1, 1)
    return outline(s)


def sheet(name, rows, cols_per, cell):
    w, h = cell
    ncols = max(sum(c for _, c, _ in cols_per[r]) for r in range(len(rows)))
    img = pygame.Surface((w * ncols, h * len(rows)), pygame.SRCALPHA)
    meta = {"cell": [w, h], "rows": rows, "anims": {}}
    return img, meta, ncols


def main() -> None:
    pygame.init()
    OUT.mkdir(parents=True, exist_ok=True)
    dirs = ["s", "n", "e"]
    total = sum(n for _, n, _ in ANIMS)
    img = pygame.Surface((W * total, H * len(dirs)), pygame.SRCALPHA)
    meta = {"cell": [W, H], "dirs": dirs, "foot": FY, "anims": {}}
    x = 0
    for a, n, fps in ANIMS:
        meta["anims"][a] = {"start": x // W if False else x, "n": n, "fps": fps}
        for r, d in enumerate(dirs):
            for i in range(n):
                img.blit(hero(d, a, i, n), ((x + i) * W if False else (x + i) * W, r * H))
        x += n
    pygame.image.save(img, str(OUT / "hero.png"))
    (OUT / "hero.json").write_text(json.dumps(meta))
    SW = 32
    foes = [("walk", 4, 8), ("windup", 2, 14), ("lunge", 1, 1)]
    img = pygame.Surface((SW * sum(n for _, n, _ in foes), SW), pygame.SRCALPHA)
    meta = {"cell": [SW, SW], "foot": 28, "anims": {}}
    x = 0
    for a, n, fps in foes:
        meta["anims"][a] = {"start": x, "n": n, "fps": fps}
        for i in range(n):
            img.blit(spirit(a, i, n), ((x + i) * SW, 0))
        x += n
    pygame.image.save(img, str(OUT / "enemy.png"))
    (OUT / "enemy.json").write_text(json.dumps(meta))
    print("ok", total, "images héros")


if __name__ == "__main__":
    main()
