import sys

from .game import Game

Game().run(int(sys.argv[sys.argv.index("--frames") + 1]) if "--frames" in sys.argv else None)
