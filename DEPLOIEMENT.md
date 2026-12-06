# Mise en ligne sur un VPS IONOS (Ubuntu 24.04 ou AlmaLinux 9)

Ce guide met « Mon Poulailler » en ligne sur ton VPS, en HTTPS, avec une sauvegarde automatique de la base chaque nuit.
Compte environ 30 minutes, dont une bonne partie d'attente.

**Il te faut :**
- ton VPS IONOS, installé avec **Ubuntu 24.04** ou **AlmaLinux 9** (les scripts détectent le système tout seuls) ;
- un **nom de domaine**, par exemple `mon-poulailler.fr` ;
- le **fuseau horaire du poulailler**, par exemple `Europe/Paris`, `Africa/Abidjan`, `Africa/Douala`, `America/Montreal`.

> ⚠️ Ne publie jamais ton mot de passe root ni le fichier `/etc/poulailler/env`. Le dépôt GitHub est public : aucun secret ne doit y être enregistré.

---

## 1. Récupérer l'adresse IP et le mot de passe du VPS

Dans l'espace client IONOS, va dans **Serveurs & Cloud**, puis clique sur ton VPS. Note deux informations :
- l'**adresse IP** (de la forme `82.165.xx.xx`) ;
- l'**utilisateur** (`root`) et le **mot de passe initial**.

Dans les réglages réseau du VPS (rubrique **Pare-feu** ou **Stratégie de pare-feu**, le libellé peut varier), vérifie que ces ports entrants sont autorisés :
**22** (SSH), **80** (HTTP) et **443** (HTTPS).

## 2. Faire pointer le domaine vers le VPS

Dans IONOS, va dans **Domaines & SSL**, choisis ton domaine, puis **DNS**, et ajoute cet enregistrement :

| Type | Nom d'hôte | Pointe vers |
|---|---|---|
| **A** | `poulailler` | l'adresse IP du VPS |

Ton application sera alors accessible à l'adresse `poulailler.mon-poulailler.fr`. Si tu préfères utiliser le domaine nu (`mon-poulailler.fr`), mets `@` comme nom d'hôte.

S'il existe déjà un enregistrement **A** ou **AAAA** pour ce même nom d'hôte, supprime-le.
La prise en compte prend de quelques minutes à une heure.

## 3. Se connecter au serveur

Sur Windows, ouvre **PowerShell**. Sur Mac ou Linux, ouvre le **Terminal**. Tape :

```bash
ssh root@ADRESSE_IP_DU_VPS
```

Réponds `yes` à la première question, puis colle le mot de passe root. Rien ne s'affiche pendant que tu tapes, c'est normal.

## 4. Télécharger le projet sur le serveur

Sur **Ubuntu** :

```bash
apt-get update && apt-get install -y git
```

Sur **AlmaLinux** :

```bash
dnf install -y git
```

```bash
git clone https://github.com/BINAZON-Giovanni/poultry-farm-manager.git /srv/poulailler
```

## 5. Lancer l'installation

Remplace les trois valeurs par les tiennes : le domaine, ton email, le fuseau horaire **du poulailler**.

```bash
bash /srv/poulailler/deploy/installer.sh poulailler.mon-poulailler.fr ton.email@exemple.com Europe/Paris
```

Le script installe et configure tout le serveur :
- le système à jour, avec les mises à jour de sécurité automatiques ;
- Python et Node.js, puis la compilation de l'application (5 à 10 minutes) ;
- gunicorn et nginx, qui font tourner l'application et la rendent accessible ;
- un pare-feu (ufw sur Ubuntu, firewalld sur AlmaLinux), qui n'ouvre que les ports SSH, HTTP et HTTPS ;
- le certificat **HTTPS** gratuit (Let's Encrypt) ;
- une **sauvegarde de la base chaque nuit à 3 h 15**, conservée 30 jours.

Sur AlmaLinux, le script installe aussi un SQLite récent pour l'application (celui du système est trop ancien pour Django) et règle SELinux pour nginx : tu n'as rien à faire.

Si le script signale que le domaine ne pointe pas encore vers le serveur, attends que le DNS se mette à jour (étape 2). Lance ensuite la commande `certbot` qu'il affiche.

## 6. Créer ton compte administrateur

```bash
bash /srv/poulailler/deploy/gerer.sh createsuperuser
```

Le script te demande un identifiant, un email et un mot de passe.

Ouvre ensuite **https://poulailler.mon-poulailler.fr** et connecte-toi. Tu peux utiliser ton identifiant ou ton email.

## 7. Préparer l'application pour ton père

1. Dans **Lots**, crée la ou les bandes de poules. Dans **Rations**, vérifie la grille de rationnement et les paramètres.
2. Dans **Utilisateurs**, crée son compte avec le profil **Exploitant**.
3. Sur sa tablette, ouvre l'adresse du site :
   - **Android (Chrome)** : menu **⋮**, puis **Ajouter à l'écran d'accueil** (ou **Installer l'application**) ;
   - **iPad (Safari)** : bouton **Partager**, puis **Sur l'écran d'accueil**.
4. Connecte-le **une première fois avec du réseau**. Ensuite, l'application fonctionne même sans connexion : les saisies partent automatiquement quand le réseau revient.

---

## Au quotidien

### Mettre à jour l'application après des modifications

Une fois les changements envoyés sur GitHub, connecte-toi au serveur et lance :

```bash
bash /srv/poulailler/deploy/mettre-a-jour.sh
```

Le script sauvegarde la base, récupère la dernière version, recompile, applique les migrations et redémarre l'application.

### Sauvegardes

Les sauvegardes sont dans `/var/backups/poulailler/` (une par nuit, gardées 30 jours).
Pense à en **copier une sur ton ordinateur** de temps en temps. Si le VPS est perdu, ses sauvegardes sont perdues avec lui. Depuis ton ordinateur :

```bash
scp "root@ADRESSE_IP_DU_VPS:/var/backups/poulailler/*.gz" .
```

Pour faire une sauvegarde manuelle tout de suite :

```bash
bash /srv/poulailler/deploy/sauvegarder.sh
```

### Commandes utiles

| Besoin | Commande |
|---|---|
| L'application tourne-t-elle ? | `systemctl status poulailler` |
| Voir les erreurs récentes | `journalctl -u poulailler -n 50` |
| Redémarrer l'application | `systemctl restart poulailler` |
| Changer un mot de passe | `bash /srv/poulailler/deploy/gerer.sh changepassword giovanni` |
| Modifier la configuration (fuseau, domaine…) | `nano /etc/poulailler/env`, puis `systemctl restart poulailler` |
| Renouvellement HTTPS | automatique (vérification : `certbot renew --dry-run`) |

### Héberger d'autres sites sur le même VPS

Chaque projet a son propre dossier dans `/srv`, son propre service systemd et son propre fichier nginx dans `/etc/nginx/sites-available/`.
Pour un nouveau site, crée un enregistrement DNS (par exemple `blog.mon-poulailler.fr`) et un fichier nginx sur le même modèle.
Lance ensuite `certbot --nginx -d blog.mon-poulailler.fr` pour activer son HTTPS.
