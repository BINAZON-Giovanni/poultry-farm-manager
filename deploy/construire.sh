#!/usr/bin/env bash
# Installe les dépendances, compile le frontend et met la base à jour.
# Appelé par installer.sh et mettre-a-jour.sh (en root) : tout s'exécute avec l'utilisateur « poulailler ».
set -euo pipefail

DOSSIER=/srv/poulailler
UTILISATEUR=poulailler
CONFIG=/etc/poulailler/env

MAISON=/var/lib/poulailler/maison   # caches npm/pip hors du dossier du projet
mkdir -p "$MAISON" && chown "$UTILISATEUR:$UTILISATEUR" "$MAISON" && chmod 750 "$MAISON"

en_app() { sudo -u "$UTILISATEUR" env HOME="$MAISON" NG_CLI_ANALYTICS=false bash -c "$1"; }

# Django 6 demande Python 3.12 ou plus : sur AlmaLinux 9, le « python3 » par défaut est trop ancien
PYTHON=python3
command -v python3.12 >/dev/null && PYTHON=python3.12

echo "--- Backend : environnement Python ($($PYTHON --version))"
# (Re)crée l'environnement s'il manque ou s'il est cassé (ex. Python du système mis à jour)
en_app "cd $DOSSIER/backend && { .venv/bin/python -c 'import sys; assert sys.version_info >= (3, 12)' 2>/dev/null \
  || { rm -rf .venv && $PYTHON -m venv .venv; }; } \
  && .venv/bin/pip install -q --upgrade pip && .venv/bin/pip install -q -r requirements.txt gunicorn"

# SQLite du système trop ancien pour Django 6 (AlmaLinux 9 : 3.34) : SQLite récent via sqlean.py
# (pris en compte automatiquement par config/settings.py)
en_app "cd $DOSSIER/backend && .venv/bin/python -c 'import sqlite3, sys; sys.exit(sqlite3.sqlite_version_info < (3, 37))' \
  || { echo 'SQLite système trop ancien : installation de sqlean.py'; .venv/bin/pip uninstall -q -y pysqlite3-binary 2>/dev/null; .venv/bin/pip install -q sqlean.py; }"

echo "--- Frontend : compilation Angular (quelques minutes)"
en_app "cd $DOSSIER/frontend && npm ci --no-audit --no-fund --loglevel=error && npx ng build"

echo "--- Base de données et fichiers statiques"
en_app "set -a && . $CONFIG && set +a && cd $DOSSIER/backend \
  && .venv/bin/python manage.py migrate --noinput && .venv/bin/python manage.py collectstatic --noinput -v 0 \
  && .venv/bin/python manage.py check --deploy --fail-level ERROR"
