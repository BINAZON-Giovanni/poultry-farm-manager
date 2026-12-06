#!/usr/bin/env bash
# Lance une commande Django en production avec la bonne configuration.
#     sudo bash /srv/poulailler/deploy/gerer.sh createsuperuser
#     sudo bash /srv/poulailler/deploy/gerer.sh changepassword giovanni
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Lancez ce script avec sudo." >&2; exit 1; }
[[ $# -ge 1 ]] || { echo "Usage : sudo bash deploy/gerer.sh <commande django> [arguments]" >&2; exit 1; }

cd /srv/poulailler/backend
exec sudo -u poulailler env HOME=/var/lib/poulailler/maison bash -c 'set -a && . /etc/poulailler/env && set +a && exec .venv/bin/python manage.py "$@"' _ "$@"
