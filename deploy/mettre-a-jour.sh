#!/usr/bin/env bash
# Met à jour l'application en production avec la dernière version de GitHub.
#     sudo bash /srv/poulailler/deploy/mettre-a-jour.sh
set -euo pipefail

DOSSIER=/srv/poulailler
[[ $EUID -eq 0 ]] || { echo "Lancez ce script avec sudo." >&2; exit 1; }

echo "--- Sauvegarde de la base avant mise à jour"
bash "$DOSSIER/deploy/sauvegarder.sh"

echo "--- Récupération de la dernière version"
sudo -u poulailler env HOME=/var/lib/poulailler/maison git -C "$DOSSIER" pull --ff-only

bash "$DOSSIER/deploy/construire.sh"

echo "--- Redémarrage"
systemctl restart poulailler
sleep 2
systemctl is-active --quiet poulailler && echo "Mise à jour terminée ✓" || { journalctl -u poulailler -n 30 --no-pager; exit 1; }
