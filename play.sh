#!/usr/bin/env bash
# Lance Errance. Crée l'environnement au premier lancement.
set -e
cd "$(dirname "$0")"
if [ ! -d .venv ]; then python3 -m venv .venv && .venv/bin/pip install -q pygame-ce pytest; fi
exec .venv/bin/python -m errance "$@"
