#!/usr/bin/env bash
# Installe les dépendances, compile le frontend et met la base à jour.
# Appelé par installer.sh et mettre-a-jour.sh (en root) : tout s'exécute avec l'utilisateur « poulailler ».
set -euo pipefail

DOSSIER=/srv/poulailler
UTILISATEUR=poulailler
CONFIG=/etc/poulailler/env

MAISON=/var/lib/poulailler/maison   # caches npm/pip hors du dossier du projet
mkdir -p "$MAISON" && chown "$UTILISATEUR:$UTILISATEUR" "$MAISON"

en_app() { sudo -u "$UTILISATEUR" env HOME="$MAISON" NG_CLI_ANALYTICS=false bash -c "$1"; }

echo "--- Backend : environnement Python"
en_app "cd $DOSSIER/backend && { [ -d .venv ] || python3 -m venv .venv; } \
  && .venv/bin/pip install -q --upgrade pip && .venv/bin/pip install -q -r requirements.txt gunicorn"

echo "--- Frontend : compilation Angular (quelques minutes)"
en_app "cd $DOSSIER/frontend && npm ci --no-audit --no-fund --loglevel=error && npx ng build"

echo "--- Base de données et fichiers statiques"
en_app "set -a && . $CONFIG && set +a && cd $DOSSIER/backend \
  && .venv/bin/python manage.py migrate --noinput && .venv/bin/python manage.py collectstatic --noinput -v 0 \
  && .venv/bin/python manage.py check --deploy --fail-level ERROR"
