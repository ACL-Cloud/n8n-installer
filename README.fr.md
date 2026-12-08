# n8n-installer

Installez [n8n](https://n8n.io) sur un VPS en une commande : n8n, PostgreSQL 18 et HTTPS automatique, avec sauvegardes quotidiennes et mise à jour en une commande.

```bash
curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
```

Pas de domaine ? Appuyez sur Entrée à la question du domaine : l'installeur utilise un nom gratuit `n8n.<votre-ip>.sslip.io` avec un vrai certificat Let's Encrypt. Avec votre domaine, créez d'abord un enregistrement A vers le serveur :

```bash
sudo bash install.sh --domain n8n.exemple.fr --email vous@exemple.fr --timezone Europe/Paris
```

[English](README.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Italiano](README.it.md) · [Português](README.pt.md) · [Русский](README.ru.md)

## Ce qu'il fait

1. Vérifie le serveur (RAM, disque, architecture) et propose un fichier swap de 2 Go sous 2 Go de RAM.
2. Attend la fin des mises à jour automatiques d'un VPS neuf, puis installe Docker Engine depuis docker.com si besoin.
3. Prend la dernière version stable de n8n et la fixe : un redémarrage ne vous met jamais à jour par surprise.
4. Écrit `/opt/n8n/.env` (droits 600) avec une `N8N_ENCRYPTION_KEY` et un mot de passe de base aléatoires, et `/opt/n8n/compose.yml` :
   - `postgres:18` avec contrôle de santé (données dans le volume `db-data`),
   - `n8nio/n8n:<version>` avec `WEBHOOK_URL`, `N8N_PROXY_HOPS`, cookies sécurisés, fuseau horaire et purge des exécutions (14 jours) bien réglés,
   - n8n n'écoute que sur `127.0.0.1:5678`.
5. Lance un proxy Caddy partagé dans `/opt/edge-proxy` qui obtient et renouvelle le certificat, et ouvre les ports 80/443 dans UFW ou firewalld s'ils sont actifs.
6. Attend `/healthz`, vérifie l'URL HTTPS, installe `n8n-ctl` et un minuteur de sauvegarde nocturne.

Relancer l'installeur garde votre clé de chiffrement, votre mot de passe et vos réglages, et met la configuration à jour.

## Au quotidien

```bash
sudo n8n-ctl status          # conteneurs, santé, dernière sauvegarde, disque et RAM
sudo n8n-ctl update          # sauvegarde, puis dernière version stable (ou --version 3.5.4)
sudo n8n-ctl backup          # sauvegarde immédiate
sudo n8n-ctl restore /var/backups/n8n/n8n-20261208-031500.tar.gz
sudo n8n-ctl logs
sudo n8n-ctl uninstall       # garde les volumes de données ; --purge les supprime
```

## Sauvegardes

Chaque nuit vers 03:15 (minuteur systemd `n8n-backup.timer`), gardées 14 jours (`--keep N`), dans `/var/backups/n8n/`. Chaque archive contient :

- `n8n.dump` : la base PostgreSQL (`pg_dump`, format custom),
- `export/workflows` et `export/credentials` : chaque workflow et identifiant en JSON (les identifiants restent chiffrés avec votre clé), importables dans n'importe quel n8n,
- `n8n-home.tar` : le dossier de données de n8n,
- `.env` et `compose.yml` : sans le `.env`, les identifiants chiffrés sont illisibles. Copiez les sauvegardes hors du serveur.

`n8n-ctl update` et `n8n-ctl restore` font une sauvegarde avant d'agir.

## Options

| Option | Défaut | |
|---|---|---|
| `--domain NOM` | `n8n.<ip>.sslip.io` | Domaine qui pointe vers le serveur |
| `--email ADRESSE` | aucun | Avis d'expiration Let's Encrypt |
| `--timezone ZONE` | fuseau du serveur | Utilisé par le déclencheur Schedule |
| `--version X.Y.Z` | dernière stable | Version de n8n |
| `--sqlite` | PostgreSQL | SQLite, pour des essais seulement |
| `--no-proxy` | Caddy | Gardez votre Nginx/Traefik ; n8n reste sur `127.0.0.1:5678` |
| `--swap TAILLE` | proposé sous 2 Go | Taille du swap, ex. `2G` |
| `--keep N` | 14 | Sauvegardes gardées |
| `-y`, `--yes` | | Aucune question |
| `--lang en\|fr\|de\|es\|it\|pt\|ru` | selon `$LANG` | Langue des messages |

## Prérequis

- Debian 11/12/13, Ubuntu 20.04 à 26.04, Rocky Linux ou AlmaLinux 8 à 10, x86_64 ou arm64
- 1 Go de RAM minimum (2 Go conseillés avec PostgreSQL et quelques workflows), 5 Go de disque libre
- Ports 80 et 443 joignables depuis internet pour le certificat
- Accès root

## Fichiers

| Chemin | |
|---|---|
| `/opt/n8n/.env` | Réglages et secrets ; ajoutez-y toute [variable d'environnement n8n](https://docs.n8n.io/hosting/configuration/environment-variables/), elle est gardée aux relances |
| `/opt/n8n/compose.yml` | La pile ; vos modifications sont copiées dans `compose.yml.bak` avant réécriture |
| `/opt/n8n/files` | Monté en `/files` dans n8n, pour le nœud Read/Write Files |
| `/opt/edge-proxy` | Caddy partagé (`sites/*.caddy`, un fichier par appli) |
| `/var/backups/n8n` | Sauvegardes |
| `/var/log/n8n-installer.log` | Journal d'installation |

## FAQ

**Puis-je faire tourner d'autres applis sur le même serveur ?** Oui. Le proxy Caddy est partagé : [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) ajoute une IA privée à côté de n8n avec le même proxy, et vous pouvez déposer votre propre fichier `sites/<appli>.caddy`.

**Les webhooks affichent des URL `localhost`.** Relancez l'installeur avec `--domain` : il réécrit `WEBHOOK_URL` et `N8N_EDITOR_BASE_URL`.

**Et l'assistant n8n / le bac à sable ?** n8n 3 propose un bac à sable de code optionnel pour son assistant. Il utilise un conteneur privilégié, il n'est donc pas installé ici. Suivez [le guide de n8n](https://docs.n8n.io/hosting/) si vous le voulez ; tout le reste fonctionne sans.

**Mode queue avec workers ?** Pas couvert : une seule instance n8n suffit très largement à la plupart des usages. Ouvrez une issue si vous en avez besoin.

**Comment utiliser des modèles d'IA locaux dans mes workflows ?** Installez [ai-vps-installer](https://github.com/ACL-Cloud/ai-vps-installer) sur le même serveur, puis relancez cet installeur : il relie n8n au réseau de l'IA, et l'identifiant Ollama de n8n fonctionne avec l'URL `http://ollama:11434`. Rien n'est exposé sur internet.

## Tests

```bash
bash -n install.sh && shellcheck install.sh
```

Chaque version est installée sur une VM Debian 13 neuve : installation, `n8n-ctl status`, sauvegarde, restauration, mise à jour et désinstallation.

## Contribuer

Issues et pull requests bienvenues. Gardez un seul fichier, `shellcheck` propre, les messages dans les 7 langues avec `T "english" "français" "deutsch" "español" "italiano" "português" "русский"` (l'anglais sert de secours quand une traduction manque), et testez sur une VM neuve. Les idées se discutent dans les [Discussions](https://github.com/ACL-Cloud/n8n-installer/discussions).

## Hébergement

Besoin d'un serveur pour n8n ? Cet installeur est testé sur les [VPS n8n ACLClouds](https://aclclouds.com/fr/vps/n8n?utm_source=github&utm_campaign=n8n-installer), où la plus petite offre (2 vCPU, 8 Go de RAM) fait tourner n8n, PostgreSQL et un petit modèle d'IA local côte à côte.

## Licence

MIT, (c) ACLClouds. n8n est sous [Sustainable Use License](https://github.com/n8n-io/n8n/blob/master/LICENSE.md).
