"""Progression permanente : les Souvenirs, dépensés au Foyer entre deux morts. Logique pure, sans pygame."""
from __future__ import annotations

# nom : (titre, description par niveau, coûts par niveau)
PERKS = {
    "coeur": ("Cœur du Foyer", "+1 cœur de départ", (3, 5, 8)),
    "main": ("Main sûre", "+1 dégât", (8, 16)),
    "fiole": ("Étoile captive", "+1 charge de magie", (4, 8)),
    "pas": ("Pas léger", "+6 % de vitesse", (3, 4, 5)),
    "sablier": ("Sablier du Foyer", "esquive 10 % plus rapide", (3, 4, 5)),
    "relique": ("Don de la Veilleuse", "une relique dès le départ", (10,)),
}
ORDER = list(PERKS)


def earned(depth: int, souls: int, bosses: int) -> int:
    """Fragments rapportés d'une marche : 1 par panneau, plus les Souvenirs pris aux ennemis (3 et plus chacun, 25 par Gardien)."""
    return depth + souls + bosses * 10


def level(save: dict, name: str) -> int:
    return int(save.get("perks", {}).get(name, 0))


def cost(save: dict, name: str) -> int | None:
    """Prix du prochain niveau, ou None s'il est au maximum."""
    costs = PERKS[name][2]
    lv = level(save, name)
    return costs[lv] if lv < len(costs) else None


def buy(save: dict, name: str) -> bool:
    c = cost(save, name)
    if c is None or save.get("fragments", 0) < c:
        return False
    save["fragments"] -= c
    save.setdefault("perks", {})[name] = level(save, name) + 1
    return True


def apply(world, perks: dict) -> None:
    """Applique les bonus permanents à un monde neuf."""
    p = world.player
    p.max_hp += 2 * perks.get("coeur", 0)
    p.hp = p.max_hp
    p.damage += perks.get("main", 0)
    p.max_mana += perks.get("fiole", 0)
    p.mana = float(p.max_mana)
    p.speed *= 1.06 ** perks.get("pas", 0)
    p.dash_k *= .9 ** perks.get("sablier", 0)
    if perks.get("relique"):
        world._relic()
        world.events.clear()
