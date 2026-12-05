"""Entrées : clavier et manette Xbox (ou compatible) vers une structure Input unique."""
from __future__ import annotations

import pygame

from .sim import Input

DEAD = 0.28


class Controls:
    def __init__(self) -> None:
        self.pad = None
        self._prev = {"attack": False, "dash": False, "start": False, "magic": False}
        self.connect()

    def connect(self) -> None:
        """Prend la première manette reconnue (contrôleur SDL : mêmes noms de boutons pour Xbox, PlayStation, Switch)."""
        try:
            from pygame._sdl2 import controller as sc
            sc.init()
            for i in range(pygame.joystick.get_count()):
                if sc.is_controller(i):
                    self.pad = sc.Controller(i)
                    return
        except Exception:
            self.pad = None

    @property
    def pad_name(self) -> str:
        try:
            return self.pad.name if self.pad else ""
        except Exception:
            return ""

    def _pad_state(self):
        mx = my = 0.0
        atk = dash = start = mag = False
        if self.pad:
            try:
                ax = self.pad.get_axis(pygame.CONTROLLER_AXIS_LEFTX) / 32767
                ay = self.pad.get_axis(pygame.CONTROLLER_AXIS_LEFTY) / 32767
                mx, my = (ax, ay) if abs(ax) > DEAD or abs(ay) > DEAD else (0.0, 0.0)
                b = self.pad.get_button
                mx += b(pygame.CONTROLLER_BUTTON_DPAD_RIGHT) - b(pygame.CONTROLLER_BUTTON_DPAD_LEFT)
                my += b(pygame.CONTROLLER_BUTTON_DPAD_DOWN) - b(pygame.CONTROLLER_BUTTON_DPAD_UP)
                atk = bool(b(pygame.CONTROLLER_BUTTON_X) or b(pygame.CONTROLLER_BUTTON_B))
                dash = bool(b(pygame.CONTROLLER_BUTTON_A) or b(pygame.CONTROLLER_BUTTON_RIGHTSHOULDER)
                            or self.pad.get_axis(pygame.CONTROLLER_AXIS_TRIGGERRIGHT) > 12000)
                mag = bool(b(pygame.CONTROLLER_BUTTON_Y) or b(pygame.CONTROLLER_BUTTON_LEFTSHOULDER))
                start = bool(b(pygame.CONTROLLER_BUTTON_START))
            except Exception:
                self.pad = None
        return mx, my, atk, dash, start, mag

    def read(self) -> tuple[Input, bool]:
        """Retourne (Input de l'image, appui sur Pause)."""
        k = pygame.key.get_pressed()
        mx = (k[pygame.K_RIGHT] or k[pygame.K_d]) - (k[pygame.K_LEFT] or k[pygame.K_a] or k[pygame.K_q])
        my = (k[pygame.K_DOWN] or k[pygame.K_s]) - (k[pygame.K_UP] or k[pygame.K_w] or k[pygame.K_z])
        atk = bool(k[pygame.K_j] or k[pygame.K_SPACE])
        dash = bool(k[pygame.K_k] or k[pygame.K_LSHIFT])
        start = bool(k[pygame.K_ESCAPE] or k[pygame.K_p])
        mag = bool(k[pygame.K_l] or k[pygame.K_e])
        pmx, pmy, patk, pdash, pstart, pmag = self._pad_state()
        mx, my = float(mx) + pmx, float(my) + pmy
        atk, dash, start, mag = atk or patk, dash or pdash, start or pstart, mag or pmag
        out = Input(mx, my, atk and not self._prev["attack"], dash and not self._prev["dash"], mag and not self._prev["magic"])
        pause = start and not self._prev["start"]
        self._prev.update(attack=atk, dash=dash, start=start, magic=mag)
        return out, pause
