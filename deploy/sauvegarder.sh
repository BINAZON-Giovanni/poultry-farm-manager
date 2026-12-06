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
sqlite3 "$BASE" ".backup '$FICHIER'"
gzip "$FICHIER"
chmod 600 "$FICHIER.gz"
find "$SAUVEGARDES" -name 'poulailler-*.sqlite3.gz' -mtime +30 -delete
echo "$(date '+%F %T') Sauvegarde : $FICHIER.gz"
