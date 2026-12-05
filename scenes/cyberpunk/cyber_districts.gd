class_name CyberDistricts
extends RefCounted
## Typologies de quartiers du biome cyberpunk. Données pures : le moteur (HD2DDistrictMap) ne sait rien de ces types.
## "w" = poids d'apparition de chaque module dans le quartier (0 = jamais, 1 = très fréquent) ; les règles de placement les lisent.

const TYPES := {
	&"market": {
		"label": "marché nocturne", "floors": [3, 6], "height": 1.0, "lot": [4.2, 6.5], "variants": [1, 0, 5, 1], "podium": [0, 1, 5],
		"palette": 3, "lit": 0.55, "annex": 0.8, "setback": 0.1, "twin": 0.05, "gap": 0.12, "podium_floors": [1, 1],
		"tints": [Color(0.95, 0.9, 0.82), Color(0.82, 0.88, 0.9), Color(0.9, 0.84, 0.8)], "accent": Color("62ff40"),
		"w": {"ac": 0.5, "balcony": 0.3, "duct": 0.1, "pipe": 0.3, "stairs": 0.3, "awning": 0.85, "stall": 0.8, "shopfront": 1.0, "poster": 0.85,
				"blade": 0.9, "signband": 0.95, "vent": 0.3, "tank": 0.1, "billboard": 0.35, "trash": 0.5, "door": 0.6, "vending": 0.7, "antenna": 0.4, "roof_ac": 0.4},
	},
	&"residential": {
		"label": "habitat dense", "floors": [6, 13], "height": 1.0, "lot": [5.0, 8.0], "variants": [4, 0, 4, 4], "podium": [0, 3],
		"palette": 2, "lit": 0.42, "annex": 0.4, "setback": 0.4, "twin": 0.25, "gap": 0.06, "podium_floors": [1, 2],
		"tints": [Color(0.9, 0.86, 0.8), Color(0.78, 0.8, 0.78), Color(0.85, 0.78, 0.7)], "accent": Color("ffb868"),
		"w": {"ac": 0.95, "balcony": 0.8, "duct": 0.15, "pipe": 0.6, "stairs": 0.6, "awning": 0.3, "stall": 0.15, "shopfront": 0.5, "poster": 0.4,
				"blade": 0.4, "signband": 0.5, "vent": 0.35, "tank": 0.5, "billboard": 0.15, "trash": 0.55, "door": 0.9, "vending": 0.4, "antenna": 0.6, "roof_ac": 0.7},
	},
	&"industrial": {
		"label": "zone industrielle", "floors": [6, 15], "height": 1.1, "lot": [7.0, 11.0], "variants": [2, 3, 3, 0], "podium": [3, 2],
		"palette": 0, "lit": 0.2, "annex": 0.5, "setback": 0.3, "twin": 0.35, "gap": 0.1, "podium_floors": [1, 2],
		"tints": [Color(0.7, 0.7, 0.68), Color(0.62, 0.64, 0.64), Color(0.76, 0.7, 0.62)], "accent": Color("ff8a2a"),
		"w": {"ac": 0.25, "balcony": 0.0, "duct": 0.9, "pipe": 0.95, "stairs": 0.7, "awning": 0.1, "stall": 0.05, "shopfront": 0.1, "poster": 0.15,
				"blade": 0.2, "signband": 0.25, "vent": 0.8, "tank": 0.8, "billboard": 0.25, "trash": 0.35, "door": 0.5, "vending": 0.1, "antenna": 0.5, "roof_ac": 0.3},
	},
	&"technical": {
		"label": "corridor technique", "floors": [8, 18], "height": 1.15, "lot": [5.0, 8.0], "variants": [5, 2, 1, 5], "podium": [3, 5],
		"palette": 1, "lit": 0.3, "annex": 0.3, "setback": 0.5, "twin": 0.3, "gap": 0.08, "podium_floors": [1, 2],
		"tints": [Color(0.74, 0.8, 0.82), Color(0.66, 0.72, 0.76), Color(0.8, 0.82, 0.82)], "accent": Color("38e8d4"),
		"w": {"ac": 0.4, "balcony": 0.1, "duct": 0.9, "pipe": 0.5, "stairs": 0.3, "awning": 0.1, "stall": 0.0, "shopfront": 0.3, "poster": 0.2,
				"blade": 0.5, "signband": 0.4, "vent": 1.0, "tank": 0.2, "billboard": 0.5, "trash": 0.25, "door": 0.5, "vending": 0.3, "antenna": 0.9, "roof_ac": 0.5},
	},
}


static func params(t: StringName) -> Dictionary:
	return TYPES[t]
