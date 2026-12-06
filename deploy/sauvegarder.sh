#!/usr/bin/env bash
# Sauvegarde cohérente de la base SQLite (même pendant que l'application tourne).
# Lancé chaque nuit par cron ; les sauvegardes de plus de 30 jours sont supprimées.
set -euo pipefail

BASE=/var/lib/poulailler/db.sqlite3
SAUVEGARDES=/var/backups/poulailler
mkdir -p "$SAUVEGARDES"

if [[ ! -f "$BASE" ]]; then
  echo "$(date '+%F %T') Pas encore de base à sauvegarder."
  exit 0
fi

FICHIER="$SAUVEGARDES/poulailler-$(date +%Y%m%d-%H%M%S).sqlite3"
# API de sauvegarde SQLite, via le Python de l'application (même version de SQLite qu'elle)
cd /srv/poulailler/backend
.venv/bin/python - "$BASE" "$FICHIER" <<'EOF'
import sqlite3
import sys

if sqlite3.sqlite_version_info < (3, 37):
    try:
        import sqlean as sqlite3
    except ImportError:
        pass
source = sqlite3.connect(f"file:{sys.argv[1]}?mode=ro", uri=True)
copie = sqlite3.connect(sys.argv[2])
source.backup(copie)
copie.close()
source.close()
EOF
gzip "$FICHIER"
chmod 600 "$FICHIER.gz"
find "$SAUVEGARDES" -name 'poulailler-*.sqlite3.gz' -mtime +30 -delete
echo "$(date '+%F %T') Sauvegarde : $FICHIER.gz"
