"""Feuillage pixel art multicouche, sans contour noir : amas de « touffes » de feuilles éclairées par une sphère, ordonnés en trois couches
(fond sombre, milieu, avant clair et clairsemé). Le moteur superpose les trois couches avec un léger décalage en profondeur sur chaque
extrémité de branche. Les bords sont irréguliers (feuilles individuelles), la teinte des bords du bas est assombrie (ombre propre) au lieu
d'un trait noir. Palettes cohérentes par famille."""
from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

from ..core import ASSETS, register, rng
from .vegetation import _bayer_at, ramp

PALETTES = {
    "oak": ramp("#10261a", "#1a3b24", "#27522c", "#386c34", "#528a40", "#78a850", "#a4c868"),
    "beech": ramp("#1c2c18", "#2c421c", "#42602a", "#5c7e34", "#7e9c44", "#a4b856", "#cad070"),
    "autumn": ramp("#2c1418", "#4c1e1c", "#74301c", "#9c4a20", "#c06a28", "#dc8c3a", "#f0b858"),
    "conifer": ramp("#0a1c1a", "#102e28", "#184234", "#235a40", "#34744c", "#4c8e5a", "#72ac70"),
    "light": ramp("#24361c", "#37502a", "#4f6c36", "#6c8a44", "#8ca856", "#b0c670", "#d2e090"),
    "fern": ramp("#142a1a", "#1e4224", "#2c5c2e", "#3e7a38", "#58963f", "#7ab254", "#a0cc6c"),
}
LIGHT = np.array([-.5, -.75, .45])
LIGHT /= np.linalg.norm(LIGHT)


def _field(g, w: int, h: int, n_puffs: int, spread: tuple[float, float], base_r: tuple[float, float]) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w] + .5
    f = np.zeros((h, w))
    for _ in range(n_puffs):
        cx = w / 2 + g.normal(0, w * spread[0])
        cy = h / 2 + g.normal(0, h * spread[1])
        r = g.uniform(*base_r) * min(w, h)
        d2 = ((xx - cx) ** 2 + ((yy - cy) * 1.15) ** 2) / (r * r)
        f = np.maximum(f, np.clip(1 - d2, 0, 1) ** .6)
    return f


# Grammaire de feuille : bord = largeur(u) le long de la nervure médiane (u de 0 à 1).
def _leaf_width(kind: str, u: float) -> float:
    base = np.sin(np.pi * min(max(u, 0), 1)) ** (.8 if kind != "light" else 1.1)
    if kind in ("oak", "autumn"):
        return base * (1 + .38 * np.sin(u * 3.0 * np.pi))                  # lobes
    if kind == "beech":
        return base * (1 - .25 * u)                                        # ovale pointu
    return base * (1 - .5 * u)                                             # bouleau : triangulaire


def _draw_leaf(cv, zb, x: float, y: float, ang: float, L: float, Wd: float, kind: str, pal, tone: float, depth: float, light_ang: float) -> None:
    h, w = cv.shape[:2]
    ca, sa = np.cos(ang), np.sin(ang)
    r = int(L) + 2
    for yy in range(int(y) - r, int(y) + r + 1):
        for xx in range(int(x) - r, int(x) + r + 1):
            if not (0 <= xx < w and 0 <= yy < h):
                continue
            dx, dy = xx + .5 - x, yy + .5 - y
            u = (dx * ca + dy * sa) / L
            v = (-dx * sa + dy * ca)
            if 0 <= u <= 1 and abs(v) <= Wd * .5 * _leaf_width(kind, u) + .15 and depth >= zb[yy, xx]:
                side = v / (Wd * .5 + 1e-6)                                # face éclairée d'un côté de la nervure
                t = tone + (.35 if side * np.cos(light_ang - ang) > 0 else -.25) + (.3 if abs(v) < .45 else 0)
                idx = int(np.clip(np.floor(t + .5), 0, len(pal) - 1))
                cv[yy, xx, :3] = pal[idx]
                cv[yy, xx, 3] = 255
                zb[yy, xx] = depth


def _twig(cv, x0: float, y0: float, ang: float, ln: float, pal_bark) -> list[tuple[float, float, float]]:
    pts = []
    h, w = cv.shape[:2]
    for s in range(int(ln)):
        x, y = x0 + np.cos(ang) * s, y0 + np.sin(ang) * s
        xi, yi = int(x), int(y)
        if 0 <= xi < w and 0 <= yi < h and cv[yi, xi, 3] == 0:
            cv[yi, xi, :3] = pal_bark
            cv[yi, xi, 3] = 255
        pts.append((x, y, ang))
    return pts


def leaf_cluster(seed: int, family: str, layer: int, w: int = 96, h: int = 78) -> np.ndarray:
    """Amas de feuillage généré par grammaire : rameaux ramifiés dont les nœuds portent des feuilles alternes (angle divergent 137,5°),
    feuilles dessinées selon le profil de l'espèce, teinte pilotée par l'éclairage de l'amas (sphère) + un décalage par rameau (variation
    structurée, pas de bruit pixel par pixel). layer 0 : fond sombre dense ; 1 : milieu ; 2 : avant clair et clairsemé."""
    g = rng(seed, "cluster2", family, str(layer))
    pal = PALETTES[family]
    kind = "oak" if family in ("oak",) else ("autumn" if family == "autumn" else ("beech" if family == "beech" else "light"))
    f = _field(g, w, h, int(w * h / 650) + int(g.integers(0, 3)), (.2, .16), (.17, .28))
    gy, gx = np.gradient(f)
    nrm = np.stack([-gx * 4, -gy * 4, np.clip(f, 0, 1) + .3], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True) + 1e-9
    lam = np.clip((nrm * LIGHT).sum(-1), -1, 1)
    cv = np.zeros((h, w, 4), np.uint8)
    zb = np.full((h, w), -1e9)
    shift = {0: -1.3, 1: 0.0, 2: 1.2}[layer]
    n_leaves = int({0: 800, 1: 560, 2: 260}[layer] * w * h / 7500)
    Lf, Wf = {0: (9.0, 5.2), 1: (8.0, 4.8), 2: (6.5, 4.0)}[layer]
    if kind == "light":
        Lf, Wf = Lf * .8, Wf * .85
    bark = (62, 44, 34)
    placed = 0
    guard = 0
    light_ang = np.arctan2(LIGHT[1], LIGHT[0])
    while placed < n_leaves and guard < 1500:
        guard += 1
        # un rameau part d'un point de l'enveloppe, dirigé vers l'extérieur ; ramifications d'ordre 2
        for _ in range(60):
            x0, y0 = g.uniform(4, w - 4), g.uniform(4, h - 4)
            if f[int(y0), int(x0)] > .35:
                break
        out = np.arctan2(y0 - h / 2, x0 - w / 2) + g.normal(0, .5)
        twig_tone = g.normal(0, .55)
        queue = [(x0, y0, out, g.uniform(9, 15), 0)]
        while queue:
            x, y, a, ln, order = queue.pop()
            pts = _twig(cv, x, y, a, ln, bark) if layer < 2 else [(x + np.cos(a) * s, y + np.sin(a) * s, a) for s in range(int(ln))]
            side = 1 if g.random() < .5 else -1
            for k, (px, py, pa) in enumerate(pts):
                if k % 2 == 1 or k == len(pts) - 1:
                    side = -side                                         # feuilles alternes
                    la = pa + side * np.radians(g.uniform(35, 70)) + (0 if k < len(pts) - 1 else -side * .9)
                    ix, iy = int(np.clip(px, 0, w - 1)), int(np.clip(py, 0, h - 1))
                    if f[iy, ix] < .22:
                        continue
                    under = max(0.0, iy / h - .45) * 2.2
                    tone = 3.2 + lam[iy, ix] * 2.1 + shift + twig_tone - under + (f[iy, ix] - .5)
                    _draw_leaf(cv, zb, px, py, la, Lf * g.uniform(.85, 1.15), Wf * g.uniform(.85, 1.15), kind, pal, tone, f[iy, ix] + g.uniform(0, .15), light_ang)
                    placed += 1
                if order < 2 and k > 2 and k % 4 == 0 and g.random() < .8:
                    queue.append((px, py, pa + side * np.radians(g.uniform(35, 60)), ln * .6, order + 1))
    holes = int({0: 1, 1: 3, 2: 6}[layer] * w * h / 3300)
    yy2, xx2 = np.mgrid[0:h, 0:w]
    for _ in range(holes):
        cx, cy, r = int(g.integers(4, w - 4)), int(g.integers(4, h - 4)), int(g.integers(2, 4))
        cv[((xx2 - cx) ** 2 + (yy2 - cy) ** 2) < r * r, 3] = 0
    return cv


def conifer_frond(seed: int, layer: int, w: int = 72, h: int = 56) -> np.ndarray:
    """Étage de conifère par grammaire à chevrons : de l'axe partent des ramilles qui retombent ; chaque ramille porte des paires d'aiguilles
    à angle constant vers l'avant, plus courtes vers l'extrémité."""
    g = rng(seed, "frond2", str(layer))
    pal = PALETTES["conifer"]
    cv = np.zeros((h, w, 4), np.uint8)
    zb = np.full((h, w), -1e9)
    shift = {0: -1.3, 1: 0.0, 2: 1.0}[layer]
    n = {0: 15, 1: 13, 2: 9}[layer]
    ox, oy = w / 2, 5.0
    for i in range(n):
        side = (i - (n - 1) / 2) / ((n - 1) / 2)
        a0 = np.pi / 2 + side * np.radians(g.uniform(52, 72))
        ln = g.uniform(30, 44) * (1 - .2 * abs(side))
        depth = g.uniform(0, 1)
        x, y, a = ox + g.normal(0, 3), oy + g.normal(0, 1), a0
        for s in range(int(ln)):
            a += (np.pi / 2 - a) * .05 + side * .012                     # la ramille s'incurve vers le bas
            x += np.cos(a) * .95
            y += np.sin(a) * .95
            t = s / ln
            xi, yi = int(x), int(y)
            if not (0 <= xi < w - 1 and 0 <= yi < h - 1):
                break
            lam = -side * .5 + (.4 - t * .8)
            tone = int(np.clip(2.6 + lam * 2 + shift + depth, 0, len(pal) - 1))
            if depth >= zb[yi, xi]:
                cv[yi, xi, :3] = pal[max(0, tone - 1)]
                cv[yi, xi, 3] = 255
                zb[yi, xi] = depth
            if s > 1:                                    # paire d'aiguilles
                nl = max(2, int(8 * (1 - t) + 2))
                for sd in (-1, 1):
                    na = a + sd * np.radians(58)
                    for k in range(1, nl):
                        nx, ny = int(x + np.cos(na) * k), int(y + np.sin(na) * k * .9)
                        if 0 <= nx < w and 0 <= ny < h and depth + .05 >= zb[ny, nx]:
                            cv[ny, nx, :3] = pal[int(np.clip(tone + (1 if sd * side > 0 else 0), 0, len(pal) - 1))]
                            cv[ny, nx, 3] = 255
                            zb[ny, nx] = depth + .05
    return cv


def fern_big(seed: int, w: int = 64, h: int = 40) -> np.ndarray:
    """Fougère pinnée : frondes arquées dont le rachis porte des paires de pinnules symétriques, longueur en fuseau (max au milieu), pointe enroulée."""
    g = rng(seed, "fern2")
    pal = PALETTES["fern"]
    cv = np.zeros((h, w, 4), np.uint8)
    n = int(g.integers(6, 9))
    for i in range(n):
        side = (i - (n - 1) / 2) / ((n - 1) / 2)
        L = g.uniform(26, 36) * (1 - .18 * abs(side))
        a = np.pi / 2 - side * np.radians(g.uniform(55, 80))               # angle depuis l'horizontale
        x, y = w / 2 + side * 2, h - 2
        for s in range(int(L)):
            u = s / L
            a += -side * (.015 + .06 * u * u) * 1.0                        # arque, curl final
            x += np.cos(a) * 1.0
            y -= np.sin(a) * 1.0
            xi, yi = int(round(x)), int(round(y))
            if not (0 <= xi < w and 0 <= yi < h):
                break
            cv[yi, xi, :3] = pal[1]
            cv[yi, xi, 3] = 255
            if s >= 3 and s % 2 == 1 and u < .97:
                ll = max(1.0, 7.0 * np.sin(np.pi * (u ** .8)) * (1 - .15 * abs(side)))
                for sd in (-1, 1):
                    pa = a + sd * np.radians(62)
                    for k in range(1, int(ll) + 1):
                        nx, ny = int(round(x + np.cos(pa) * k)), int(round(y - np.sin(pa) * k * .8 + k * .25))
                        if 0 <= nx < w and 0 <= ny < h:
                            tone = 3 + (sd < 0) + (k > ll * .6) * (1 if u > .4 else 0)
                            cv[ny, nx, :3] = pal[int(min(tone, len(pal) - 1))]
                            cv[ny, nx, 3] = 255
    return cv


def shrub(seed: int, family: str = "oak", w: int = 68, h: int = 46, berries: bool = False) -> np.ndarray:
    """Buisson dense : amas de feuilles aplati à la base, qui se fond dans le sol (base assombrie, pas de trait noir)."""
    cv = leaf_cluster(seed, family, 1, w, h)
    g = rng(seed, "shrub")
    cv2 = leaf_cluster(seed + 1, family, 2, w, h)
    m = cv2[..., 3] > 0
    cv[m] = cv2[m]
    cv[int(h * .8):, :, 3] = 0                                            # base plate, posée au sol
    if berries:
        ys, xs = np.nonzero(cv[..., 3])
        for _ in range(8):
            i = int(g.integers(len(ys)))
            cv[ys[i], xs[i], :3] = (206, 60, 70)
            cv[ys[i], min(w - 1, xs[i] + 1), :3] = (240, 130, 130)
    return cv


def build_all(seed: int = 42) -> list[Path]:
    out_dir = ASSETS / "sprites" / "foliage"
    out_dir.mkdir(parents=True, exist_ok=True)
    made: dict[str, np.ndarray] = {}
    for fam in ("oak", "beech", "autumn", "light"):
        for variant in range(3):
            for layer in range(3):
                made[f"{fam}_{variant}_l{layer}"] = leaf_cluster(seed + variant * 7, fam, layer)
    for variant in range(3):
        for layer in range(3):
            made[f"conifer_{variant}_l{layer}"] = conifer_frond(seed + variant * 5, layer)
    for i in range(4):
        made[f"fern_{i}"] = fern_big(seed + 100 + i)
    for i in range(3):
        made[f"shrub_{i}"] = shrub(seed + 200 + i, "oak" if i < 2 else "beech")
    made["shrub_berry_0"] = shrub(seed + 210, "oak", berries=True)
    made["shrub_dark_0"] = shrub(seed + 220, "conifer")
    files = []
    for name, cv in made.items():
        p = out_dir / f"{name}.png"
        Image.fromarray(cv, "RGBA").save(p)
        files.append(p)
    register("sprites", "foliage", files, seed, {"count": len(files)})
    return files
