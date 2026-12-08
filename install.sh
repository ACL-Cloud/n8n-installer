#!/usr/bin/env bash
# install.sh - self-host n8n on a VPS in one command.
#
# n8n + PostgreSQL 18 + automatic HTTPS (Caddy, Let's Encrypt) with Docker
# Compose. Works with your own domain, or with no domain at all thanks to a
# free <your-ip>.sslip.io name. Also: daily backups, one-command update,
# restore, status, logs and uninstall.
#
# Debian 11/12/13, Ubuntu 20.04/22.04/24.04/26.04, Rocky Linux / AlmaLinux 8/9/10.
#
# Source: https://github.com/ACL-Cloud/n8n-installer
# License: MIT (c) ACLClouds

set -Eeuo pipefail

SCRIPT_VERSION="1.0.0"
REPO_URL="https://github.com/ACL-Cloud/n8n-installer"
ABOUT_URL="https://aclclouds.com/en/vps/n8n?utm_source=github&utm_medium=cli&utm_campaign=n8n-installer"

# ---------------------------------------------------------------- paths
N8N_DIR=/opt/n8n
EDGE_DIR=/opt/edge-proxy           # shared Caddy, also used by ACL-Cloud/ai-vps-installer
EDGE_NET=edge
BACKUP_DIR=/var/backups/n8n
LOG_FILE=/var/log/n8n-installer.log
CLI_BIN=/usr/local/bin/n8n-ctl

# -------------------------------------------------------------- options
ACTION=install
DOMAIN=""
EMAIL=""
TZ_NAME=""
N8N_VERSION=""
USE_POSTGRES=1
ASSUME_YES=0
KEEP_BACKUPS=14
SWAP_SIZE=""
UI_LANG=""
PURGE=0
RESTORE_FILE=""
NO_PROXY=0

# -------------------------------------------------------------- i18n
detect_lang() {
  if [[ -z $UI_LANG ]]; then
    case "${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}" in fr*) UI_LANG=fr ;; *) UI_LANG=en ;; esac
  fi
}
# T "english" "français"
T() { if [[ $UI_LANG == fr ]]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'; else B='' D='' G='' Y='' R='' N=''; fi
log()  { printf '%s\n' "$*" >>"$LOG_FILE" 2>/dev/null || true; }
say()  { printf '%s\n' "$*"; log "$*"; }
step() { printf '\n%s==> %s%s\n' "$B" "$*" "$N"; log "==> $*"; }
ok()   { printf '  %s✓%s %s\n' "$G" "$N" "$*"; log "ok: $*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$*" >&2; log "warn: $*"; }
die()  { printf '%sError:%s %s\n' "$R" "$N" "$*" >&2; log "error: $*"; exit 1; }
trap 'die "$(T "line $LINENO failed: $BASH_COMMAND (details in $LOG_FILE)" "la ligne $LINENO a échoué : $BASH_COMMAND (détails dans $LOG_FILE)")"' ERR

ask() { # ask "question" default -> REPLY
  local q=$1 def=${2:-}
  if (( ASSUME_YES )) || [[ ! -t 0 ]]; then REPLY=$def; return; fi
  read -r -p "  $q ${def:+[$def] }" REPLY
  REPLY=${REPLY:-$def}
}
confirm() { # confirm "question" (default yes)
  (( ASSUME_YES )) && return 0
  [[ -t 0 ]] || return 0
  local a; read -r -p "  $1 [Y/n] " a
  [[ -z $a || $a =~ ^[YyOo] ]]
}

usage() {
  cat <<EOF
${B}n8n-installer${N} $SCRIPT_VERSION - $(T "self-host n8n with PostgreSQL and HTTPS in one command" "n8n auto-hébergé avec PostgreSQL et HTTPS en une commande")

$(T "Usage" "Utilisation"): sudo bash install.sh [options]
       n8n-ctl <status|update|backup|restore FILE|logs|uninstall>

$(T "Install options" "Options d'installation"):
  --domain NAME        $(T "domain pointing to this server (default: <ip>.sslip.io)" "domaine qui pointe vers ce serveur (défaut : <ip>.sslip.io)")
  --email ADDRESS      $(T "e-mail for Let's Encrypt expiry notices (optional)" "e-mail pour les avis Let's Encrypt (facultatif)")
  --timezone ZONE      $(T "e.g. Europe/Paris (default: the server's)" "ex. Europe/Paris (défaut : celui du serveur)")
  --version X.Y.Z      $(T "n8n version (default: latest stable)" "version de n8n (défaut : dernière stable)")
  --sqlite             $(T "use SQLite instead of PostgreSQL (small tests only)" "SQLite au lieu de PostgreSQL (petits tests seulement)")
  --no-proxy           $(T "no Caddy: n8n listens on 127.0.0.1:5678 behind your own proxy" "sans Caddy : n8n écoute sur 127.0.0.1:5678 derrière votre proxy")
  --swap SIZE          $(T "create a swap file, e.g. 2G (asked if RAM < 2 GB)" "crée un fichier swap, ex. 2G (proposé si RAM < 2 Go)")
  --keep N             $(T "daily backups to keep (default 14)" "sauvegardes quotidiennes gardées (défaut 14)")
  -y, --yes            $(T "no questions, use defaults" "aucune question, valeurs par défaut")
  --lang en|fr         $(T "language of messages" "langue des messages")

$(T "Other actions" "Autres actions"):
  --status | --update | --backup | --restore FILE | --logs | --uninstall [--purge]
  -h, --help | --version | --about

$(T "Examples" "Exemples"):
  curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
  sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
  sudo n8n-ctl update

$(T "Need a server for it? n8n VPS from ACLClouds" "Besoin d'un serveur ? VPS n8n chez ACLClouds"): $ABOUT_URL
EOF
}

parse_args() {
  while (($#)); do
    case $1 in
      --domain) DOMAIN=${2:?}; shift ;;
      --email) EMAIL=${2:?}; shift ;;
      --timezone) TZ_NAME=${2:?}; shift ;;
      --version) if [[ ${2:-} =~ ^[0-9] ]]; then N8N_VERSION=$2; shift; else echo "$SCRIPT_VERSION"; exit 0; fi ;;
      --sqlite) USE_POSTGRES=0 ;;
      --no-proxy) NO_PROXY=1 ;;
      --swap) SWAP_SIZE=${2:?}; shift ;;
      --keep) KEEP_BACKUPS=${2:?}; shift ;;
      -y|--yes) ASSUME_YES=1 ;;
      --lang) UI_LANG=${2:?}; shift ;;
      --status|status) ACTION=status ;;
      --update|update) ACTION=update ;;
      --backup|backup) ACTION=backup ;;
      --restore|restore) ACTION=restore; RESTORE_FILE=${2:?}; shift ;;
      --logs|logs) ACTION=logs ;;
      --uninstall|uninstall) ACTION=uninstall ;;
      --purge) PURGE=1 ;;
      --about) ACTION=about ;;
      -h|--help|help) ACTION=help ;;
      *) detect_lang; die "$(T "unknown option: $1 (see --help)" "option inconnue : $1 (voir --help)")" ;;
    esac
    shift
  done
  [[ $KEEP_BACKUPS =~ ^[0-9]+$ ]] || die "--keep: number expected"
}

# ------------------------------------------------------------ checks
need_root() { [[ $EUID -eq 0 ]] || die "$(T "run as root: sudo bash install.sh" "lancez en root : sudo bash install.sh")"; }

OS_ID="" OS_VER="" PKG=""
detect_os() {
  [[ -r /etc/os-release ]] || die "$(T "unsupported system (no /etc/os-release)" "système non pris en charge (pas de /etc/os-release)")"
  # shellcheck disable=SC1091
  . /etc/os-release
  OS_ID=$ID OS_VER=${VERSION_ID:-}
  case $OS_ID in
    debian|ubuntu) PKG=apt ;;
    rocky|almalinux|rhel|centos|fedora) PKG=dnf ;;
    *) case " ${ID_LIKE:-} " in *" debian "*) PKG=apt ;; *" rhel "*|*" fedora "*) PKG=dnf ;; *) die "$(T "unsupported distribution: $OS_ID" "distribution non prise en charge : $OS_ID")" ;; esac ;;
  esac
  [[ $(uname -m) =~ ^(x86_64|aarch64)$ ]] || die "$(T "n8n images exist for x86_64 and arm64 only" "les images n8n existent seulement pour x86_64 et arm64")"
}

# A fresh VPS often runs unattended-upgrades or cloud-init apt at boot: wait for it.
wait_pkg_lock() {
  local waited=0
  # (unattended-upgrade-shutdown is an idle helper that runs forever: not matched)
  while pgrep -x 'apt|apt-get|dpkg|dnf|yum' >/dev/null 2>&1 || pgrep -f '/usr/bin/unattended-upgrade( |$)' >/dev/null 2>&1; do
    (( waited == 0 )) && say "  $(T "waiting for the system package manager to finish (automatic updates)..." "attente de la fin du gestionnaire de paquets (mises à jour automatiques)...")"
    (( waited >= 600 )) && die "$(T "the package manager has been busy for 10 minutes" "le gestionnaire de paquets est occupé depuis 10 minutes")"
    sleep 5; waited=$((waited + 5))
  done
}

pkg_install() {
  wait_pkg_lock
  if [[ $PKG == apt ]]; then
    DEBIAN_FRONTEND=noninteractive apt-get update -qq >>"$LOG_FILE" 2>&1
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "$@" >>"$LOG_FILE" 2>&1
  else
    dnf install -y -q "$@" >>"$LOG_FILE" 2>&1
  fi
}

mem_mb() { awk '/MemTotal/ {print int($2/1024)}' /proc/meminfo; }
swap_mb() { awk '/SwapTotal/ {print int($2/1024)}' /proc/meminfo; }
disk_free_gb() { df -Pk "${1:-/}" | awk 'NR==2 {print int($4/1048576)}'; }

public_ip() {
  local ip=""
  for u in https://api.ipify.org https://ifconfig.co/ip https://icanhazip.com; do
    ip=$(curl -4 -fsS --max-time 6 "$u" 2>/dev/null | tr -d '[:space:]') || true
    [[ $ip =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && { echo "$ip"; return; }
  done
  ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src") print $(i+1)}'
}

port_owner() { # prints the process listening on TCP port $1, empty if free
  ss -Hltnp "sport = :$1" 2>/dev/null | sed -n 's/.*users:(("\([^"]*\)".*/\1/p' | head -1
}

check_resources() {
  step "$(T "Checking the server" "Vérification du serveur")"
  local mem; mem=$(mem_mb)
  ok "$(T "system" "système") : ${PRETTY_NAME:-$OS_ID $OS_VER}, $(uname -m), ${mem} MB RAM, $(disk_free_gb /) GB $(T "free disk" "de disque libre")"
  (( $(disk_free_gb /) >= 5 )) || die "$(T "at least 5 GB of free disk space is needed" "il faut au moins 5 Go d'espace disque libre")"
  if (( mem < 900 )); then
    warn "$(T "n8n needs about 1 GB of RAM; this server has ${mem} MB" "n8n demande environ 1 Go de RAM ; ce serveur a ${mem} Mo")"
  fi
  if [[ -z $SWAP_SIZE ]] && (( mem < 2000 )) && (( $(swap_mb) == 0 )); then
    if confirm "$(T "Less than 2 GB of RAM and no swap. Create a 2 GB swap file?" "Moins de 2 Go de RAM et pas de swap. Créer un fichier swap de 2 Go ?")"; then SWAP_SIZE=2G; fi
  fi
}

make_swap() {
  [[ -n $SWAP_SIZE ]] || return 0
  if (( $(swap_mb) > 0 )); then ok "$(T "swap already present, left as is" "swap déjà présent, inchangé")"; return; fi
  [[ $SWAP_SIZE =~ ^[0-9]+[GM]$ ]] || die "--swap: $(T "size like 2G or 512M" "taille du type 2G ou 512M")"
  step "$(T "Creating a $SWAP_SIZE swap file" "Création d'un fichier swap de $SWAP_SIZE")"
  local f=/swapfile-n8n
  fallocate -l "$SWAP_SIZE" "$f" 2>/dev/null || dd if=/dev/zero of="$f" bs=1M count=$(( ${SWAP_SIZE%[GM]} * ( ${SWAP_SIZE: -1} == G ? 1024 : 1 ) )) status=none
  chmod 600 "$f"; mkswap "$f" >>"$LOG_FILE"; swapon "$f"
  grep -q "^$f " /etc/fstab || echo "$f none swap sw 0 0" >>/etc/fstab
  ok "$(T "swap active" "swap actif") ($SWAP_SIZE)"
}

install_docker() {
  step "Docker"
  if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    ok "$(T "already installed" "déjà installé") ($(docker --version | awk '{print $3}' | tr -d ,), compose $(docker compose version --short))"
  else
    command -v curl >/dev/null || pkg_install curl
    say "  $(T "installing Docker Engine from docker.com (get.docker.com)..." "installation de Docker Engine depuis docker.com (get.docker.com)...")"
    curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
    wait_pkg_lock
    sh /tmp/get-docker.sh >>"$LOG_FILE" 2>&1
    rm -f /tmp/get-docker.sh
    ok "Docker $(docker --version | awk '{print $3}' | tr -d ,)"
  fi
  systemctl enable --now docker >>"$LOG_FILE" 2>&1 || true
  docker info >/dev/null 2>&1 || die "$(T "Docker is installed but not running (systemctl status docker)" "Docker est installé mais ne tourne pas (systemctl status docker)")"
}

latest_n8n() {
  local v
  v=$(curl -fsS --max-time 10 https://api.github.com/repos/n8n-io/n8n/releases/latest 2>/dev/null \
      | sed -n 's/.*"tag_name": *"n8n@\([0-9][0-9.]*\)".*/\1/p' | head -1) || true
  echo "${v:-stable}"
}

# Random alphanumeric string. Reads a bounded amount of /dev/urandom so no
# command in the pipe gets SIGPIPE (which pipefail would turn into an error).
rand() { local s; s=$(head -c 2048 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9'); printf '%s' "${s:0:${1:-32}}"; }

# ------------------------------------------------------------ setup
choose_settings() {
  step "$(T "Settings" "Réglages")"
  local ip; ip=$(public_ip)
  if [[ -f $N8N_DIR/.env ]]; then
    # Re-run on an installed server: keep the existing settings.
    DOMAIN=${DOMAIN:-$(sed -n 's/^N8N_HOST=//p' "$N8N_DIR/.env")}
    TZ_NAME=${TZ_NAME:-$(sed -n 's/^GENERIC_TIMEZONE=//p' "$N8N_DIR/.env")}
    # Keep the installed version; use n8n-ctl update (or --version) to change it.
    N8N_VERSION=${N8N_VERSION:-$(sed -n 's/^N8N_VERSION=//p' "$N8N_DIR/.env")}
  fi
  if [[ -z $DOMAIN && $NO_PROXY -eq 0 ]]; then
    local def=""
    [[ -n $ip ]] && def="n8n.${ip//./-}.sslip.io"
    ask "$(T "Domain for n8n (Enter = $def, a free name that points to this IP):" "Domaine pour n8n (Entrée = $def, un nom gratuit qui pointe vers cette IP) :")" "$def"
    DOMAIN=$REPLY
  fi
  [[ $NO_PROXY -eq 1 && -z $DOMAIN ]] && DOMAIN=localhost
  [[ $DOMAIN =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || die "$(T "invalid domain: $DOMAIN" "domaine invalide : $DOMAIN")"
  DOMAIN=${DOMAIN,,}

  if (( ! NO_PROXY )) && [[ $DOMAIN != *.sslip.io && $DOMAIN != *.nip.io && -n $ip ]]; then
    local resolved
    resolved=$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk '{print $1; exit}') || true
    if [[ -z $resolved ]]; then
      warn "$(T "$DOMAIN does not resolve yet. Create an A record to $ip, HTTPS starts once it does." "$DOMAIN ne résout pas encore. Créez un enregistrement A vers $ip, le HTTPS démarre dès qu'il résout.")"
    elif [[ $resolved != "$ip" ]]; then
      warn "$(T "$DOMAIN points to $resolved, this server is $ip (fine behind a CDN proxy, otherwise fix the A record)" "$DOMAIN pointe vers $resolved, ce serveur est $ip (normal derrière un proxy CDN, sinon corrigez l'enregistrement A)")"
    else
      ok "$DOMAIN → $ip"
    fi
  fi

  if [[ -z $TZ_NAME ]]; then
    TZ_NAME=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo UTC)
    [[ -n $TZ_NAME ]] || TZ_NAME=UTC
  fi
  [[ -e /usr/share/zoneinfo/$TZ_NAME ]] || warn "$(T "unknown timezone $TZ_NAME" "fuseau inconnu $TZ_NAME")"

  [[ -n $N8N_VERSION ]] || N8N_VERSION=$(latest_n8n)
  ok "n8n $N8N_VERSION, $(T "database" "base") $( ((USE_POSTGRES)) && echo "PostgreSQL 18" || echo SQLite), $(T "timezone" "fuseau") $TZ_NAME"
  ok "URL : $( ((NO_PROXY)) && echo "http://127.0.0.1:5678 ($(T "your proxy" "votre proxy"))" || echo "https://$DOMAIN")"
}

write_env() {
  install -d -m 700 "$N8N_DIR"
  local env=$N8N_DIR/.env key pgpw
  if [[ -f $env ]]; then
    key=$(sed -n 's/^N8N_ENCRYPTION_KEY=//p' "$env")
    pgpw=$(sed -n 's/^POSTGRES_PASSWORD=//p' "$env")
  fi
  key=${key:-$(rand 40)}
  pgpw=${pgpw:-$(rand 32)}
  local proto=https url="https://$DOMAIN/"
  (( NO_PROXY )) && { proto=http; url="http://$DOMAIN:5678/"; }
  umask 077
  cat >"$env.new" <<EOF
# Written by n8n-installer $SCRIPT_VERSION ($REPO_URL)
# Keep this file private. Losing N8N_ENCRYPTION_KEY means losing every saved credential.
N8N_VERSION=$N8N_VERSION
N8N_HOST=$DOMAIN
N8N_PORT=5678
N8N_PROTOCOL=$proto
N8N_EDITOR_BASE_URL=$url
WEBHOOK_URL=$url
N8N_PROXY_HOPS=$( ((NO_PROXY)) && echo 0 || echo 1 )
N8N_SECURE_COOKIE=$( ((NO_PROXY)) && echo false || echo true )
N8N_ENCRYPTION_KEY=$key
N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS=true
GENERIC_TIMEZONE=$TZ_NAME
TZ=$TZ_NAME
EXECUTIONS_DATA_PRUNE=true
EXECUTIONS_DATA_MAX_AGE=336
EXECUTIONS_DATA_PRUNE_MAX_COUNT=50000
N8N_GRACEFUL_SHUTDOWN_TIMEOUT=30
POSTGRES_USER=n8n
POSTGRES_DB=n8n
POSTGRES_PASSWORD=$pgpw
EOF
  if (( USE_POSTGRES )); then
    cat >>"$env.new" <<'EOF'
DB_TYPE=postgresdb
DB_POSTGRESDB_HOST=postgres
DB_POSTGRESDB_PORT=5432
DB_POSTGRESDB_DATABASE=n8n
DB_POSTGRESDB_USER=n8n
EOF
    echo "DB_POSTGRESDB_PASSWORD=$pgpw" >>"$env.new"
  fi
  # Keep any line the user added by hand.
  if [[ -f $env ]]; then
    while IFS= read -r line; do
      [[ $line =~ ^([A-Z0-9_]+)= ]] || continue
      grep -q "^${BASH_REMATCH[1]}=" "$env.new" || echo "$line" >>"$env.new"
    done <"$env"
  fi
  mv "$env.new" "$env"; chmod 600 "$env"
  umask 022
}

write_compose() {
  local f=$N8N_DIR/compose.yml
  {
    echo "# Written by n8n-installer $SCRIPT_VERSION. Edit freely; re-running the installer rewrites it (a copy is kept as compose.yml.bak)."
    echo "name: n8n"
    echo "services:"
    if (( USE_POSTGRES )); then cat <<'EOF'
  postgres:
    image: postgres:18
    restart: unless-stopped
    environment:
      POSTGRES_USER: ${POSTGRES_USER}
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: ${POSTGRES_DB}
      PGDATA: /var/lib/postgresql/data
    volumes:
      - db-data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -h localhost -U $${POSTGRES_USER} -d $${POSTGRES_DB}"]
      interval: 5s
      timeout: 5s
      retries: 20
    networks: [internal]
EOF
    fi
    cat <<'EOF'
  n8n:
    image: docker.io/n8nio/n8n:${N8N_VERSION}
    restart: unless-stopped
    env_file: .env
    volumes:
      - n8n-data:/home/node/.n8n
      - ./files:/files
EOF
    if (( USE_POSTGRES )); then printf '    depends_on:\n      postgres:\n        condition: service_healthy\n'; fi
    # Networks: internal (n8n <-> postgres), edge (Caddy), and ai_internal when
    # ai-vps-installer runs on the same server, so the Ollama node can use
    # http://ollama:11434 directly.
    local nets="internal"
    (( NO_PROXY )) || nets+=", $EDGE_NET"
    docker network inspect ai_internal >/dev/null 2>&1 && nets+=", ai_internal"
    printf '    ports:\n      - "127.0.0.1:5678:5678"\n    networks: [%s]\n' "$nets"
    cat <<'EOF'
    healthcheck:
      test: ["CMD", "node", "-e", "fetch('http://127.0.0.1:5678/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
      interval: 15s
      timeout: 5s
      retries: 20
      start_period: 30s
volumes:
  n8n-data:
EOF
    (( USE_POSTGRES )) && echo "  db-data:"
    echo "networks:"
    echo "  internal:"
    (( NO_PROXY )) || printf '  %s:\n    external: true\n' "$EDGE_NET"
    if docker network inspect ai_internal >/dev/null 2>&1; then printf '  ai_internal:\n    external: true\n'; fi
  } >"$f.new"
  [[ -f $f ]] && ! cmp -s "$f" "$f.new" && cp "$f" "$f.bak"
  mv "$f.new" "$f"
  install -d -o 1000 -g 1000 "$N8N_DIR/files"
}

# Shared Caddy reverse proxy: one container answers ports 80/443 for every
# app (n8n here, Open WebUI from ai-vps-installer...). Each app drops a file in
# $EDGE_DIR/sites/.
setup_edge() {
  (( NO_PROXY )) && return 0
  step "$(T "HTTPS reverse proxy (Caddy)" "Proxy inverse HTTPS (Caddy)")"
  docker network inspect "$EDGE_NET" >/dev/null 2>&1 || docker network create "$EDGE_NET" >>"$LOG_FILE"
  if [[ -z $(docker ps -q -f name='^edge-caddy$') ]]; then
    local p
    for p in 80 443; do
      local who; who=$(port_owner "$p")
      [[ -z $who ]] || die "$(T "port $p is already used by '$who'. Stop it, or re-run with --no-proxy and point your own proxy to 127.0.0.1:5678" "le port $p est déjà utilisé par « $who ». Arrêtez-le, ou relancez avec --no-proxy et pointez votre proxy vers 127.0.0.1:5678")"
    done
  fi
  install -d "$EDGE_DIR/sites"
  if [[ ! -f $EDGE_DIR/Caddyfile ]]; then
    {
      echo "# Shared reverse proxy written by n8n-installer. One file per site in sites/."
      if [[ -n $EMAIL ]]; then printf '{\n\temail %s\n}\n\n' "$EMAIL"; fi
      echo "import /etc/caddy/sites/*.caddy"
    } >"$EDGE_DIR/Caddyfile"
  fi
  [[ -f $EDGE_DIR/compose.yml ]] || cat >"$EDGE_DIR/compose.yml" <<EOF
# Shared HTTPS reverse proxy (Caddy). Sites live in ./sites/*.caddy
name: edge
services:
  caddy:
    image: caddy:2
    container_name: edge-caddy
    restart: unless-stopped
    ports:
      - "80:80"
      - "443:443"
      - "443:443/udp"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - ./sites:/etc/caddy/sites:ro
      - caddy-data:/data
      - caddy-config:/config
    networks: [$EDGE_NET]
volumes:
  caddy-data:
  caddy-config:
networks:
  $EDGE_NET:
    external: true
EOF
  local other
  for other in "$EDGE_DIR"/sites/*.caddy; do
    [[ -f $other && $other != "$EDGE_DIR/sites/n8n.caddy" ]] || continue
    if awk -v d="$DOMAIN" '$1 == d || $1 == d"," {found = 1} END {exit !found}' "$other"; then die "$(T "$DOMAIN is already used by $other: choose another --domain" "$DOMAIN est déjà utilisé par $other : choisissez un autre --domain")"; fi
  done
  cat >"$EDGE_DIR/sites/n8n.caddy" <<EOF
# n8n (n8n-installer)
$DOMAIN {
	encode zstd gzip
	reverse_proxy n8n-n8n-1:5678 {
		flush_interval -1
	}
}
EOF
  (cd "$EDGE_DIR" && docker compose up -d >>"$LOG_FILE" 2>&1)
  # Never leave the shared proxy broken: validate the whole config in a
  # throwaway container first, and roll our file back if it is refused.
  if ! docker run --rm -v "$EDGE_DIR/Caddyfile:/etc/caddy/Caddyfile:ro" -v "$EDGE_DIR/sites:/etc/caddy/sites:ro" \
       caddy:2 caddy validate --config /etc/caddy/Caddyfile >>"$LOG_FILE" 2>&1; then
    rm -f "$EDGE_DIR/sites/n8n.caddy"
    die "$(T "the Caddy configuration is invalid, your site file was removed (see $LOG_FILE)" "la configuration Caddy est invalide, votre fichier de site a été retiré (voir $LOG_FILE)")"
  fi
  if [[ $(docker inspect -f '{{.State.Running}} {{.State.Restarting}}' edge-caddy 2>/dev/null) == "true false" ]]; then
    docker exec edge-caddy caddy reload --config /etc/caddy/Caddyfile >>"$LOG_FILE" 2>&1 || docker restart edge-caddy >>"$LOG_FILE"
  else
    docker restart edge-caddy >>"$LOG_FILE"
  fi
  ok "$(T "Caddy answers on ports 80 and 443" "Caddy répond sur les ports 80 et 443")"
  open_firewall
}

open_firewall() {
  if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
    ufw allow 80/tcp >>"$LOG_FILE"; ufw allow 443/tcp >>"$LOG_FILE"; ufw allow 443/udp >>"$LOG_FILE"
    ok "UFW : 80, 443 $(T "open" "ouverts")"
  elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd -q --permanent --add-service=http --add-service=https; firewall-cmd -q --reload
    ok "firewalld : http, https $(T "open" "ouverts")"
  fi
}

start_stack() {
  step "$(T "Starting n8n" "Démarrage de n8n")"
  say "  $(T "pulling images (first time: 1 to 3 minutes)..." "téléchargement des images (la première fois : 1 à 3 minutes)...")"
  (cd "$N8N_DIR" && docker compose pull -q >>"$LOG_FILE" 2>&1 && docker compose up -d --remove-orphans >>"$LOG_FILE" 2>&1)
  wait_healthy
}

wait_healthy() {
  local _
  for _ in $(seq 1 90); do
    if curl -fsS --max-time 3 http://127.0.0.1:5678/healthz >/dev/null 2>&1; then
      ok "$(T "n8n is up" "n8n répond")"
      return 0
    fi
    sleep 2
  done
  (cd "$N8N_DIR" && docker compose logs --tail 40 n8n) || true
  die "$(T "n8n did not start in 3 minutes (logs above)" "n8n n'a pas démarré en 3 minutes (journaux ci-dessus)")"
}

check_https() {
  (( NO_PROXY )) && return 0
  local _ code
  for _ in $(seq 1 30); do
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 "https://$DOMAIN/healthz" 2>/dev/null) || code=000
    if [[ $code == 200 ]]; then ok "HTTPS : https://$DOMAIN"; return 0; fi
    sleep 4
  done
  warn "$(T "HTTPS is not answering yet. Check that $DOMAIN points here and ports 80/443 are open at your provider: docker logs edge-caddy" "le HTTPS ne répond pas encore. Vérifiez que $DOMAIN pointe ici et que les ports 80/443 sont ouverts chez votre hébergeur : docker logs edge-caddy")"
}

install_cli() {
  # n8n-ctl: the same script, kept on the server for update/backup/restore.
  local self=${BASH_SOURCE[0]:-}
  if [[ -n $self && -f $self ]]; then
    install -m 755 "$self" "$CLI_BIN"
  else
    curl -fsSL "https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh" -o "$CLI_BIN" && chmod 755 "$CLI_BIN"
  fi
}

setup_backups() {
  step "$(T "Daily backups" "Sauvegardes quotidiennes")"
  install -d -m 700 "$BACKUP_DIR"
  cat >/etc/systemd/system/n8n-backup.service <<EOF
[Unit]
Description=n8n backup (n8n-installer)
After=docker.service
[Service]
Type=oneshot
ExecStart=$CLI_BIN --backup --yes --keep $KEEP_BACKUPS
EOF
  cat >/etc/systemd/system/n8n-backup.timer <<'EOF'
[Unit]
Description=Daily n8n backup
[Timer]
OnCalendar=*-*-* 03:15:00
RandomizedDelaySec=20m
Persistent=true
[Install]
WantedBy=timers.target
EOF
  systemctl daemon-reload
  systemctl enable --now n8n-backup.timer >>"$LOG_FILE" 2>&1
  ok "$(T "every night at ~03:15, kept $KEEP_BACKUPS days, in $BACKUP_DIR" "chaque nuit vers 03:15, gardées $KEEP_BACKUPS jours, dans $BACKUP_DIR")"
}

# ------------------------------------------------------------ actions
require_installed() { [[ -f $N8N_DIR/compose.yml ]] || die "$(T "n8n is not installed here ($N8N_DIR missing)" "n8n n'est pas installé ici ($N8N_DIR absent)")"; }
uses_postgres() { grep -q '^DB_TYPE=postgresdb' "$N8N_DIR/.env"; }
dc() { (cd "$N8N_DIR" && docker compose "$@"); }

do_backup() {
  require_installed
  install -d -m 700 "$BACKUP_DIR"
  local stamp tmp out
  stamp=$(date +%Y%m%d-%H%M%S)
  tmp=$(mktemp -d)
  out=$BACKUP_DIR/n8n-$stamp.tar.gz
  cp "$N8N_DIR/.env" "$N8N_DIR/compose.yml" "$tmp/"
  if uses_postgres; then
    dc exec -T postgres pg_dump -U n8n -d n8n --format=custom >"$tmp/n8n.dump"
  fi
  # Workflows and credentials (still encrypted with N8N_ENCRYPTION_KEY) as JSON too:
  # readable, and importable into any n8n.
  local ex=$N8N_DIR/files/.backup-export
  rm -rf "$ex"; install -d -o 1000 -g 1000 "$ex"
  local exlog; exlog=$(mktemp)
  if dc exec -T -u node n8n n8n export:workflow --all --separate --output=/files/.backup-export/workflows >"$exlog" 2>&1; then
    dc exec -T -u node n8n n8n export:credentials --all --separate --output=/files/.backup-export/credentials >>"$exlog" 2>&1 || true
    mv "$ex" "$tmp/export"
  elif grep -q 'No workflows found' "$exlog"; then
    rm -rf "$ex"   # nothing to export yet
  else
    rm -rf "$ex"; warn "$(T "JSON export skipped (see $LOG_FILE)" "export JSON ignoré (voir $LOG_FILE)")"
  fi
  cat "$exlog" >>"$LOG_FILE"; rm -f "$exlog"
  # The n8n home volume: encryption key file, SQLite database if used, binary data.
  docker image inspect alpine:3 >/dev/null 2>&1 || docker pull -q alpine:3 >>"$LOG_FILE" 2>&1
  docker run --rm -v n8n_n8n-data:/data:ro alpine:3 tar -C /data -cf - . >"$tmp/n8n-home.tar"
  tar -C "$tmp" -czf "$out" .
  chmod 600 "$out"; rm -rf "$tmp"
  ok "$(T "backup" "sauvegarde") : $out ($(du -h "$out" | cut -f1))"
  # rotation
  find "$BACKUP_DIR" -maxdepth 1 -name 'n8n-*.tar.gz' -printf '%T@ %p\n' | sort -rn | tail -n +"$((KEEP_BACKUPS + 1))" | cut -d' ' -f2- | xargs -r rm -f
}

do_restore() {
  require_installed
  [[ -f $RESTORE_FILE ]] || die "$(T "file not found: $RESTORE_FILE" "fichier introuvable : $RESTORE_FILE")"
  confirm "$(T "Replace the current n8n data with $RESTORE_FILE? A backup of the current state is made first." "Remplacer les données n8n actuelles par $RESTORE_FILE ? Une sauvegarde de l'état actuel est faite avant.")" || exit 0
  KEEP_BACKUPS=1000 do_backup
  local tmp; tmp=$(mktemp -d)
  tar -C "$tmp" -xzf "$RESTORE_FILE"
  [[ -f $tmp/.env ]] || die "$(T "not an n8n-installer backup" "ce n'est pas une sauvegarde n8n-installer")"
  # The encryption key must match the data, so the .env comes from the backup.
  cp "$tmp/.env" "$N8N_DIR/.env"; chmod 600 "$N8N_DIR/.env"
  dc stop n8n >>"$LOG_FILE" 2>&1
  if [[ -f $tmp/n8n.dump ]] && uses_postgres; then
    dc up -d postgres >>"$LOG_FILE" 2>&1; sleep 5
    dc exec -T postgres sh -c 'dropdb -U n8n --if-exists --force n8n && createdb -U n8n n8n'
    dc exec -T postgres pg_restore -U n8n -d n8n --no-owner <"$tmp/n8n.dump"
  fi
  docker run --rm -i -v n8n_n8n-data:/data alpine:3 sh -c 'find /data -mindepth 1 -delete && tar -C /data -xf - && chown -R 1000:1000 /data' <"$tmp/n8n-home.tar"
  rm -rf "$tmp"
  dc up -d >>"$LOG_FILE" 2>&1
  wait_healthy
  ok "$(T "restored" "restauré")"
}

do_update() {
  require_installed
  local cur new
  cur=$(sed -n 's/^N8N_VERSION=//p' "$N8N_DIR/.env")
  new=${N8N_VERSION:-$(latest_n8n)}
  step "n8n $cur → $new"
  if [[ $cur == "$new" ]]; then ok "$(T "already up to date" "déjà à jour")"; fi
  KEEP_BACKUPS=${KEEP_BACKUPS} do_backup
  sed -i "s/^N8N_VERSION=.*/N8N_VERSION=$new/" "$N8N_DIR/.env"
  dc pull -q >>"$LOG_FILE" 2>&1
  dc up -d --remove-orphans >>"$LOG_FILE" 2>&1
  wait_healthy
  [[ -f $EDGE_DIR/compose.yml ]] && (cd "$EDGE_DIR" && docker compose pull -q >>"$LOG_FILE" 2>&1 && docker compose up -d >>"$LOG_FILE" 2>&1)
  docker image prune -f >>"$LOG_FILE" 2>&1 || true
  ok "$(T "n8n is now $new (the previous state is in $BACKUP_DIR)" "n8n est maintenant en $new (l'état précédent est dans $BACKUP_DIR)")"
}

do_status() {
  require_installed
  local host ver
  host=$(sed -n 's/^N8N_HOST=//p' "$N8N_DIR/.env"); ver=$(sed -n 's/^N8N_VERSION=//p' "$N8N_DIR/.env")
  printf '%sn8n%s %s  https://%s\n\n' "$B" "$N" "$ver" "$host"
  dc ps --format 'table {{.Service}}\t{{.Status}}'
  docker ps --filter name=edge-caddy --format 'table {{.Names}}\t{{.Status}}' | tail -n +2
  echo
  if curl -fsS --max-time 3 http://127.0.0.1:5678/healthz >/dev/null 2>&1; then ok "healthz 200"; else warn "healthz $(T "not answering" "ne répond pas")"; fi
  local last="" f
  for f in "$BACKUP_DIR"/n8n-*.tar.gz; do [[ -f $f && ( -z $last || $f -nt $last ) ]] && last=$f; done
  ok "$(T "last backup" "dernière sauvegarde") : ${last:-$(T none aucune)}"
  ok "$(T "disk free" "disque libre") : $(disk_free_gb /) GB, RAM $(free -m | awk '/Mem:/ {print $3"/"$2" MB"}')"
}

do_uninstall() {
  require_installed
  if (( PURGE )); then
    confirm "$(T "Delete n8n AND all its data (workflows, credentials, database)? Backups in $BACKUP_DIR are kept." "Supprimer n8n ET toutes ses données (workflows, identifiants, base) ? Les sauvegardes dans $BACKUP_DIR sont gardées.")" || exit 0
    do_backup
  else
    confirm "$(T "Stop and remove the n8n containers? Data volumes are kept (add --purge to delete them)." "Arrêter et supprimer les conteneurs n8n ? Les volumes de données sont gardés (ajoutez --purge pour les supprimer).")" || exit 0
  fi
  if (( PURGE )); then dc down -v >>"$LOG_FILE" 2>&1; else dc down >>"$LOG_FILE" 2>&1; fi
  rm -f "$EDGE_DIR/sites/n8n.caddy"
  docker exec edge-caddy caddy reload --config /etc/caddy/Caddyfile >>"$LOG_FILE" 2>&1 || true
  if [[ -d $EDGE_DIR/sites ]] && [[ -z $(ls -A "$EDGE_DIR/sites") ]]; then
    (cd "$EDGE_DIR" && docker compose down >>"$LOG_FILE" 2>&1) || true
  fi
  systemctl disable --now n8n-backup.timer >>"$LOG_FILE" 2>&1 || true
  rm -f /etc/systemd/system/n8n-backup.{service,timer}; systemctl daemon-reload
  (( PURGE )) && rm -rf "$N8N_DIR"
  ok "$(T "n8n removed" "n8n supprimé")$( ((PURGE)) || T " (data volumes kept)" " (volumes de données gardés)")"
}

report() {
  local url="https://$DOMAIN"; (( NO_PROXY )) && url="http://127.0.0.1:5678"
  cat <<EOF

${B}$(T "n8n is ready" "n8n est prêt")${N}

  ${B}$url${N}
  $(T "Open it and create the owner account (the first account becomes the owner)." "Ouvrez-le et créez le compte propriétaire (le premier compte créé est le propriétaire).")

  $(T "Files" "Fichiers")        $N8N_DIR  ($(T ".env holds your encryption key: keep a copy" ".env contient votre clé de chiffrement : gardez-en une copie"))
  $(T "Backups" "Sauvegardes")   $BACKUP_DIR
  $(T "Shared files" "Fichiers partagés") $N8N_DIR/files → /files $(T "inside n8n" "dans n8n")
  $(T "Log" "Journal")        $LOG_FILE

  n8n-ctl status | update | backup | restore FILE | logs | uninstall

  ${D}$(T "Add local AI models to your workflows" "Ajoutez des modèles d'IA locaux à vos workflows") : https://github.com/ACL-Cloud/ai-vps-installer${N}
EOF
}

main() {
  parse_args "$@"
  detect_lang
  case $ACTION in
    help) usage; exit 0 ;;
    about) echo "n8n-installer $SCRIPT_VERSION - $REPO_URL"; echo "$(T "Made by ACLClouds" "Fait par ACLClouds") - $ABOUT_URL"; exit 0 ;;
  esac
  need_root
  touch "$LOG_FILE" 2>/dev/null && chmod 600 "$LOG_FILE"
  case $ACTION in
    status) do_status ;;
    backup) do_backup ;;
    restore) do_restore ;;
    update) do_update ;;
    logs) require_installed; dc logs -f --tail 200 ;;
    uninstall) do_uninstall ;;
    install)
      detect_os
      printf '%sn8n-installer %s%s  %s\n' "$B" "$SCRIPT_VERSION" "$N" "$REPO_URL"
      check_resources
      command -v curl >/dev/null || pkg_install curl ca-certificates
      command -v ss >/dev/null || pkg_install iproute2 2>/dev/null || pkg_install iproute
      make_swap
      install_docker
      choose_settings
      write_env
      setup_edge
      write_compose
      start_stack
      check_https
      install_cli
      setup_backups
      report
      ;;
  esac
}

main "$@"
