"""Couche « HD-2D » : flou de profondeur façon maquette, halo des lumières, lumières ponctuelles, rayons, particules,
vignette et étalonnage. Pur pygame, appliqué sur l'image du monde avant l'interface."""
from __future__ import annotations

import math
import random

import pygame


def _gradient_mask(w: int, h: int, top: float, bot: float) -> pygame.Surface:
    """Masque d'alpha vertical : opaque en haut et en bas (zones floues), transparent au centre (zone nette)."""
    m = pygame.Surface((w, h), pygame.SRCALPHA)
    for y in range(h):
        t = y / h
        a = 1 - t / top if t < top else (t - (1 - bot)) / bot if t > 1 - bot else 0
        pygame.draw.line(m, (255, 255, 255, int(255 * max(0, min(1, a)) ** 1.3)), (0, y), (w, y))
    return m


def _vignette(w: int, h: int) -> pygame.Surface:
    sw, sh = 64, 56
    v = pygame.Surface((sw, sh))
    for y in range(sh):
        for x in range(sw):
            d = math.hypot((x - sw / 2) / (sw / 2), (y - sh / 2) / (sh / 2))
            k = max(0.0, min(1.0, 1.25 - d * .62))
            v.set_at((x, y), (int(255 * (.5 + .5 * k)),) * 3)
    return pygame.transform.smoothscale(v, (w, h))


def _glow(r: int, color) -> pygame.Surface:
    g = pygame.Surface((r * 2, r * 2))
    for i in range(r, 0, -2):
        k = (1 - i / r) ** 2
        pygame.draw.circle(g, tuple(int(c * k) for c in color), (r, r), i)
    return g


class Fx:
    def __init__(self, w: int, h: int) -> None:
        self.w, self.h = w, h
        self.mask = _gradient_mask(w, h, .30, .24)
        self.vig = _vignette(w, h)
        self.glow = _glow(100, (120, 82, 40))
        self.glow_cool = _glow(60, (60, 90, 140))
        self.mote = _glow(5, (255, 220, 140))
        rnd = random.Random(7)
        self.motes = [[rnd.random() * w, rnd.random() * h, rnd.uniform(.4, 1.0), rnd.uniform(2, 6)] for _ in range(26)]
        self.mote_dim = pygame.Surface((10, 10))
        self.mote_dim.blit(self.mote, (0, 0))
        self.mote_dim.fill((90, 90, 90), special_flags=pygame.BLEND_RGB_MULT)
        self.enabled = True

    def blur(self, src: pygame.Surface, k: int) -> pygame.Surface:
        small = pygame.transform.smoothscale(src, (self.w // k, self.h // k))
        return pygame.transform.smoothscale(small, (self.w, self.h))

    def apply(self, c: pygame.Surface, t: float, lights: list[tuple[float, float, float]], ambient=(222, 224, 240)) -> None:
        if not self.enabled:
            return
        w, h = self.w, self.h
        # 1. flou de profondeur (haut et bas de l'écran)
        b = self.blur(c, 4).convert_alpha()
        b.blit(self.mask, (0, 0), special_flags=pygame.BLEND_RGBA_MULT)
        c.blit(b, (0, 0))
        # 2. ambiance : on assombrit et on refroidit, les lumières reviennent ensuite en additif
        c.fill(ambient, special_flags=pygame.BLEND_RGB_MULT)
        for x, y, k in lights:
            flick = 1 + .06 * math.sin(t * 9 + x)
            g = self.glow if k >= 0 else self.glow_cool
            s = abs(k) * flick
            if s != 1:
                g = pygame.transform.smoothscale(g, (int(g.get_width() * s), int(g.get_height() * s)))
            c.blit(g, (x - g.get_width() / 2, y - g.get_height() / 2), special_flags=pygame.BLEND_RGB_ADD)
        # 3. halo : les zones claires débordent
        bright = c.copy()
        bright.fill((165, 165, 165), special_flags=pygame.BLEND_RGB_SUB)
        bright.fill((2, 2, 2), special_flags=pygame.BLEND_RGB_MULT)
        c.blit(self.blur(bright, 8), (0, 0), special_flags=pygame.BLEND_RGB_ADD)
        # 4. rayons de lumière obliques
        rays = pygame.Surface((w, h))
        for i in range(4):
            x0 = (i * 150 + t * 6) % (w + 200) - 100
            pygame.draw.polygon(rays, (14, 12, 6), [(x0, 0), (x0 + 26, 0), (x0 + 26 - 150, h), (x0 - 150, h)])
        c.blit(self.blur(rays, 4), (0, 0), special_flags=pygame.BLEND_RGB_ADD)
        # 5. particules floues (poussière et lucioles)
        for m in self.motes:
            x = (m[0] + math.sin(t * .4 * m[2] + m[3]) * 14 + t * 5 * m[2]) % w
            y = (m[1] - t * 4 * m[2]) % h
            a = .5 + .5 * math.sin(t * 1.2 + m[3])
            mo = self.mote if a > .5 else self.mote_dim
            c.blit(mo, (x - 5, y - 5), special_flags=pygame.BLEND_RGB_ADD)
        # 6. vignette
        c.blit(self.vig, (0, 0), special_flags=pygame.BLEND_RGB_MULT)
