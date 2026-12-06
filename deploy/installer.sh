#!/usr/bin/env bash
# =============================================================================
#  Installation de « Mon Poulailler » sur un VPS
#  Systèmes pris en charge : Ubuntu 24.04 (et +) et AlmaLinux / Rocky Linux 9
#
#  À lancer en root, depuis le dossier du projet cloné dans /srv/poulailler :
#     sudo bash /srv/poulailler/deploy/installer.sh poulailler.mondomaine.fr moi@email.fr Europe/Paris
#
#  Arguments :
#     1. le nom de domaine (doit déjà pointer vers l'adresse IP du VPS)
#     2. un email (avertissements d'expiration du certificat HTTPS)
#     3. le fuseau horaire du POULAILLER (facultatif, Europe/Paris par défaut)
#
#  Le script peut être relancé sans risque : il ne réinstalle que ce qui manque.
# =============================================================================
set -euo pipefail

DOMAINE="${1:-}"
EMAIL="${2:-}"
FUSEAU="${3:-Europe/Paris}"

APP=poulailler
DOSSIER=/srv/poulailler
UTILISATEUR=poulailler
CONFIG=/etc/poulailler/env
DONNEES=/var/lib/poulailler
SAUVEGARDES=/var/backups/poulailler
PORT_APP=8001   # gunicorn écoute en local uniquement ; nginx fait le lien avec Internet

vert()  { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
jaune() { printf '\033[1;33m%s\033[0m\n' "$*"; }
erreur() { printf '\033[1;31mErreur : %s\033[0m\n' "$*" >&2; exit 1; }

[[ $EUID -eq 0 ]] || erreur "lancez ce script avec sudo (ou en root)."
[[ -n "$DOMAINE" && -n "$EMAIL" ]] || erreur "usage : sudo bash deploy/installer.sh <domaine> <email> [fuseau horaire]"
[[ -f "$DOSSIER/backend/manage.py" ]] || erreur "le projet doit être cloné dans $DOSSIER (voir DEPLOIEMENT.md)."
[[ -f "/usr/share/zoneinfo/$FUSEAU" ]] || erreur "fuseau horaire inconnu : $FUSEAU (exemples : Europe/Paris, Africa/Abidjan, America/Montreal)."

# ------------------------------------------------------- détection du système
# shellcheck source=/dev/null
. /etc/os-release
case " ${ID:-} ${ID_LIKE:-} " in
  *" debian "*|*" ubuntu "*) FAMILLE=debian ;;
  *" rhel "*|*" fedora "*|*" centos "*|*" almalinux "*|*" rocky "*) FAMILLE=rhel ;;
  *) erreur "système non pris en charge : ${PRETTY_NAME:-inconnu} (Ubuntu 24.04 ou AlmaLinux 9 attendus)." ;;
esac
vert "Système détecté : ${PRETTY_NAME:-$ID} ($FAMILLE)"

# --------------------------------------------------------------------- paquets
installer_paquets_debian() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q
  apt-get upgrade -yq
  apt-get install -yq python3 python3-venv python3-dev build-essential git nginx ufw \
    certbot python3-certbot-nginx unattended-upgrades curl ca-certificates gnupg dnsutils cron
  # Mises à jour de sécurité automatiques
  dpkg-reconfigure -f noninteractive unattended-upgrades
  if ! command -v node >/dev/null || [[ "$(node -v | cut -c2- | cut -d. -f1)" -lt 22 ]]; then
    vert "Installation de Node.js 22 (pour compiler l'interface Angular)"
    curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
    apt-get install -yq nodejs
  fi
}

installer_paquets_rhel() {
  dnf -y upgrade --refresh
  dnf -y install epel-release          # dépôt EPEL : certbot
  dnf -y install python3.12 python3.12-devel python3.12-pip gcc git nginx firewalld \
    certbot python3-certbot-nginx dnf-automatic ca-certificates bind-utils cronie tar \
    policycoreutils-python-utils sudo
  # Mises à jour de sécurité automatiques
  sed -i -e 's/^upgrade_type.*/upgrade_type = security/' -e 's/^apply_updates.*/apply_updates = yes/' \
    /etc/dnf/automatic.conf
  systemctl enable --now dnf-automatic.timer
  systemctl enable --now crond
  if ! command -v node >/dev/null || [[ "$(node -v | cut -c2- | cut -d. -f1)" -lt 22 ]]; then
    vert "Installation de Node.js 22 (pour compiler l'interface Angular)"
    curl -fsSL https://rpm.nodesource.com/setup_22.x | bash -
    dnf -y install nodejs
  fi
}

vert "Mise à jour du système et installation des paquets (plusieurs minutes)"
"installer_paquets_$FAMILLE"

# Fichier d'échange : évite les manques de mémoire pendant la compilation Angular (VPS 2 Go)
if ! swapon --show | grep -q .; then
  vert "Création d'un fichier d'échange de 2 Go"
  [[ -f /swapfile ]] || dd if=/dev/zero of=/swapfile bs=1M count=2048 status=none
  chmod 600 /swapfile
  if mkswap /swapfile >/dev/null && swapon /swapfile; then
    grep -q '^/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
  else
    rm -f /swapfile
    jaune "Fichier d'échange impossible sur ce serveur : on continue sans (la compilation sera juste plus lente)."
  fi
fi

# Heure du serveur = heure du poulailler (journaux, sauvegardes)
timedatectl set-timezone "$FUSEAU" || true

# ---------------------------------------------------------------- utilisateur
vert "Utilisateur système et dossiers"
id "$UTILISATEUR" >/dev/null 2>&1 || useradd --system --home-dir "$DONNEES/maison" --shell /usr/sbin/nologin "$UTILISATEUR"
mkdir -p "$DONNEES/maison" "$SAUVEGARDES" /etc/poulailler
chown -R "$UTILISATEUR:$UTILISATEUR" "$DOSSIER" "$DONNEES"
chmod 750 "$DONNEES" "$SAUVEGARDES"
git config --system --add safe.directory "$DOSSIER" 2>/dev/null || true

# ------------------------------------------------------------- configuration
if [[ ! -f "$CONFIG" ]]; then
  vert "Création de la configuration ($CONFIG)"
  CLE=$(head -c 48 /dev/urandom | base64 | tr -d '/+=\n')
  cat > "$CONFIG" <<EOF
# Configuration de production de Mon Poulailler (ne jamais publier ce fichier)
DJANGO_DEBUG=0
DJANGO_SECRET_KEY=$CLE
DJANGO_ALLOWED_HOSTS=$DOMAINE
DJANGO_CSRF_TRUSTED_ORIGINS=https://$DOMAINE
DJANGO_TIME_ZONE=$FUSEAU
DATABASE_URL=sqlite:///$DONNEES/db.sqlite3
EOF
else
  jaune "Configuration existante conservée : $CONFIG"
fi
chown root:"$UTILISATEUR" "$CONFIG"
chmod 640 "$CONFIG"

# ---------------------------------------------------------- compilation & base
vert "Installation de l'application (backend + frontend)"
bash "$DOSSIER/deploy/construire.sh"

# --------------------------------------------------------------------- service
vert "Service systemd (gunicorn)"
cat > /etc/systemd/system/$APP.service <<EOF
[Unit]
Description=Mon Poulailler (Django / gunicorn)
After=network.target

[Service]
User=$UTILISATEUR
Group=$UTILISATEUR
WorkingDirectory=$DOSSIER/backend
EnvironmentFile=$CONFIG
Environment=HOME=$DONNEES/maison
# « python -m gunicorn » : l'exécutable lancé est l'interpréteur système (compatible SELinux)
ExecStart=$DOSSIER/backend/.venv/bin/python -m gunicorn config.wsgi:application \\
  --bind 127.0.0.1:$PORT_APP --workers 2 --timeout 60 --no-control-socket \\
  --access-logfile - --error-logfile -
Restart=always
RestartSec=3
# Durcissement
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=$DONNEES

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable $APP
systemctl restart $APP

# ----------------------------------------------------------------------- nginx
vert "Serveur web nginx"
if [[ $FAMILLE == debian ]]; then
  SITE_NGINX=/etc/nginx/sites-available/$APP
else
  SITE_NGINX=/etc/nginx/conf.d/$APP.conf
fi
IPV6=""
[[ -f /proc/net/if_inet6 ]] && IPV6="listen [::]:80;"
cat > "$SITE_NGINX" <<EOF
server {
    listen 80;
    $IPV6
    server_name $DOMAINE;

    client_max_body_size 5m;
    access_log /var/log/nginx/$APP.access.log;
    error_log  /var/log/nginx/$APP.error.log;

    location / {
        proxy_pass http://127.0.0.1:$PORT_APP;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 60s;
    }
}
EOF
if [[ $FAMILLE == debian ]]; then
  ln -sf "$SITE_NGINX" /etc/nginx/sites-enabled/$APP
  rm -f /etc/nginx/sites-enabled/default
fi
if [[ -z $IPV6 ]]; then
  # Serveur sans IPv6 : neutraliser le « listen [::]:80 » du site par défaut de nginx.conf
  sed -i 's/^\(\s*listen\s*\[::\]:80\)/#\1/' /etc/nginx/nginx.conf
fi
if command -v getenforce >/dev/null && [[ "$(getenforce)" != "Disabled" ]]; then
  # SELinux (AlmaLinux) : autoriser nginx à relayer vers l'application
  setsebool -P httpd_can_network_connect 1
fi
nginx -t
systemctl enable nginx
systemctl reload-or-restart nginx

# --------------------------------------------------------------- pare-feu
vert "Pare-feu (SSH, HTTP, HTTPS uniquement)"
if [[ $FAMILLE == debian ]]; then
  ufw allow OpenSSH >/dev/null
  ufw allow 'Nginx Full' >/dev/null
  ufw --force enable >/dev/null
else
  systemctl enable --now firewalld
  firewall-cmd --permanent --add-service=ssh --add-service=http --add-service=https >/dev/null
  firewall-cmd --reload >/dev/null
fi

# ------------------------------------------------------------ sauvegardes
vert "Sauvegarde automatique de la base chaque nuit (conservée 30 jours)"
cat > /etc/cron.d/$APP-sauvegarde <<EOF
# Sauvegarde quotidienne de la base du poulailler à 3 h 15
15 3 * * * root bash $DOSSIER/deploy/sauvegarder.sh >> /var/log/$APP-sauvegarde.log 2>&1
EOF
chmod 644 /etc/cron.d/$APP-sauvegarde

# ----------------------------------------------------------------- HTTPS
vert "Certificat HTTPS (Let's Encrypt)"
IP_SERVEUR=$(curl -fsS4 https://api.ipify.org || true)
IP_DOMAINE=$(dig +short A "$DOMAINE" | tail -n1)
if [[ -n "$IP_SERVEUR" && "$IP_SERVEUR" == "$IP_DOMAINE" ]]; then
  certbot --nginx -d "$DOMAINE" --non-interactive --agree-tos -m "$EMAIL" --redirect
  # Renouvellement automatique (Ubuntu l'active seul ; on s'en assure partout)
  systemctl enable --now certbot-renew.timer 2>/dev/null || systemctl enable --now certbot.timer 2>/dev/null || true
  HTTPS_OK=1
else
  HTTPS_OK=0
  jaune "Le domaine $DOMAINE pointe vers « ${IP_DOMAINE:-rien} » au lieu de « ${IP_SERVEUR:-?} »."
  jaune "Corrigez l'enregistrement DNS (type A) chez IONOS, attendez quelques minutes puis lancez :"
  jaune "    sudo certbot --nginx -d $DOMAINE -m $EMAIL --agree-tos --redirect"
fi

# ----------------------------------------------------------------- vérification
sleep 2
if systemctl is-active --quiet $APP && curl -fsS --noproxy "*" -o /dev/null -H "Host: $DOMAINE" http://127.0.0.1:$PORT_APP/; then
  vert "Installation terminée"
else
  jaune "L'application ne répond pas encore. Diagnostic : journalctl -u $APP -n 50"
fi
if [[ $HTTPS_OK -eq 1 ]]; then echo "Application en ligne : https://$DOMAINE"; else echo "Application (sans HTTPS pour l'instant) : http://$DOMAINE"; fi
cat <<EOF

Étape suivante : créer votre compte administrateur :
    sudo bash $DOSSIER/deploy/gerer.sh createsuperuser

Pour mettre à jour l'application après un « git push » :
    sudo bash $DOSSIER/deploy/mettre-a-jour.sh
EOF
