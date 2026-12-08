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
    case "${LC_ALL:-${LC_MESSAGES:-${LANG:-en}}}" in
      fr*) UI_LANG=fr ;; de*) UI_LANG=de ;; es*) UI_LANG=es ;; it*) UI_LANG=it ;; pt*) UI_LANG=pt ;; ru*) UI_LANG=ru ;; *) UI_LANG=en ;;
    esac
  fi
}
# T "english" "français" "deutsch" "español" "italiano" "português" "русский"
T() {
  local i
  case $UI_LANG in fr) i=2 ;; de) i=3 ;; es) i=4 ;; it) i=5 ;; pt) i=6 ;; ru) i=7 ;; *) i=1 ;; esac
  printf '%s' "${!i:-$1}"
}
# label padded to a fixed width, counted in characters so accents and Cyrillic align
pad() { local n=${#1}; printf "%s%*s" "$1" $(( n < 18 ? 18 - n : 1 )) ""; }

if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'; else B='' D='' G='' Y='' R='' N=''; fi
log()  { printf '%s\n' "$*" >>"$LOG_FILE" 2>/dev/null || true; }
say()  { printf '%s\n' "$*"; log "$*"; }
step() { printf '\n%s==> %s%s\n' "$B" "$*" "$N"; log "==> $*"; }
ok()   { printf '  %s✓%s %s\n' "$G" "$N" "$*"; log "ok: $*"; }
warn() { printf '  %s!%s %s\n' "$Y" "$N" "$*" >&2; log "warn: $*"; }
die()  { printf '%s%s:%s %s\n' "$R" "$(T Error Erreur Fehler Error Errore Erro Ошибка)" "$N" "$*" >&2; log "error: $*"; exit 1; }
trap 'die "$(T "line $LINENO failed: $BASH_COMMAND (details in $LOG_FILE)" "la ligne $LINENO a échoué : $BASH_COMMAND (détails dans $LOG_FILE)" "Zeile $LINENO fehlgeschlagen: $BASH_COMMAND (Details in $LOG_FILE)" "la línea $LINENO falló: $BASH_COMMAND (detalles en $LOG_FILE)" "riga $LINENO non riuscita: $BASH_COMMAND (dettagli in $LOG_FILE)" "a linha $LINENO falhou: $BASH_COMMAND (detalhes em $LOG_FILE)" "ошибка в строке $LINENO: $BASH_COMMAND (подробности в $LOG_FILE)")"' ERR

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
  [[ -z $a || $a =~ ^[YyOoJjSsДд] ]]
}

usage() {
  cat <<EOF
${B}n8n-installer${N} $SCRIPT_VERSION - $(T "self-host n8n with PostgreSQL and HTTPS in one command" "n8n auto-hébergé avec PostgreSQL et HTTPS en une commande" "n8n mit PostgreSQL und HTTPS in einem Befehl selbst hosten" "aloja n8n con PostgreSQL y HTTPS en un solo comando" "ospita n8n con PostgreSQL e HTTPS in un solo comando" "aloje o n8n com PostgreSQL e HTTPS num só comando" "свой n8n с PostgreSQL и HTTPS одной командой")

$(T "Usage" "Utilisation" "Verwendung" "Uso" "Uso" "Utilização" "Использование"): sudo bash install.sh [options]
       n8n-ctl <status|update|backup|restore FILE|logs|uninstall>

$(T "Install options" "Options d'installation" "Installationsoptionen" "Opciones de instalación" "Opzioni di installazione" "Opções de instalação" "Параметры установки"):
  --domain NAME        $(T "domain pointing to this server (default: <ip>.sslip.io)" "domaine qui pointe vers ce serveur (défaut : <ip>.sslip.io)" "Domain, die auf diesen Server zeigt (Standard: <ip>.sslip.io)" "dominio que apunta a este servidor (por defecto: <ip>.sslip.io)" "dominio che punta a questo server (predefinito: <ip>.sslip.io)" "domínio que aponta para este servidor (predefinição: <ip>.sslip.io)" "домен, указывающий на этот сервер (по умолчанию: <ip>.sslip.io)")
  --email ADDRESS      $(T "e-mail for Let's Encrypt expiry notices (optional)" "e-mail pour les avis Let's Encrypt (facultatif)" "E-Mail für Let's-Encrypt-Ablaufhinweise (optional)" "correo para los avisos de caducidad de Let's Encrypt (opcional)" "e-mail per gli avvisi di scadenza di Let's Encrypt (facoltativa)" "e-mail para os avisos de expiração do Let's Encrypt (opcional)" "e-mail для уведомлений Let's Encrypt об истечении (необязательно)")
  --timezone ZONE      $(T "e.g. Europe/Paris (default: the server's)" "ex. Europe/Paris (défaut : celui du serveur)" "z. B. Europe/Berlin (Standard: die des Servers)" "p. ej. Europe/Madrid (por defecto: la del servidor)" "es. Europe/Rome (predefinito: quello del server)" "ex. Europe/Lisbon (predefinição: o do servidor)" "например Europe/Moscow (по умолчанию: как на сервере)")
  --version X.Y.Z      $(T "n8n version (default: latest stable)" "version de n8n (défaut : dernière stable)" "n8n-Version (Standard: neueste stabile)" "versión de n8n (por defecto: la última estable)" "versione di n8n (predefinito: l'ultima stabile)" "versão do n8n (predefinição: a última estável)" "версия n8n (по умолчанию: последняя стабильная)")
  --sqlite             $(T "use SQLite instead of PostgreSQL (small tests only)" "SQLite au lieu de PostgreSQL (petits tests seulement)" "SQLite statt PostgreSQL verwenden (nur für kleine Tests)" "usar SQLite en lugar de PostgreSQL (solo pruebas pequeñas)" "usa SQLite invece di PostgreSQL (solo piccoli test)" "usar SQLite em vez de PostgreSQL (só testes pequenos)" "SQLite вместо PostgreSQL (только для небольших тестов)")
  --no-proxy           $(T "no Caddy: n8n listens on 127.0.0.1:5678 behind your own proxy" "sans Caddy : n8n écoute sur 127.0.0.1:5678 derrière votre proxy" "ohne Caddy: n8n lauscht auf 127.0.0.1:5678 hinter deinem eigenen Proxy" "sin Caddy: n8n escucha en 127.0.0.1:5678 detrás de tu propio proxy" "senza Caddy: n8n ascolta su 127.0.0.1:5678 dietro il tuo proxy" "sem Caddy: o n8n escuta em 127.0.0.1:5678 atrás do seu proxy" "без Caddy: n8n слушает 127.0.0.1:5678 за вашим прокси")
  --swap SIZE          $(T "create a swap file, e.g. 2G (asked if RAM < 2 GB)" "crée un fichier swap, ex. 2G (proposé si RAM < 2 Go)" "Swap-Datei anlegen, z. B. 2G (Nachfrage bei RAM < 2 GB)" "crear un archivo swap, p. ej. 2G (se pregunta si RAM < 2 GB)" "crea un file di swap, es. 2G (chiesto se RAM < 2 GB)" "criar um ficheiro swap, ex. 2G (perguntado se RAM < 2 GB)" "создать файл подкачки, например 2G (спрашивается при RAM < 2 ГБ)")
  --keep N             $(T "daily backups to keep (default 14)" "sauvegardes quotidiennes gardées (défaut 14)" "aufzubewahrende tägliche Backups (Standard 14)" "copias diarias que se conservan (por defecto 14)" "backup giornalieri da conservare (predefinito 14)" "cópias diárias a manter (predefinição 14)" "сколько хранить ежедневных копий (по умолчанию 14)")
  -y, --yes            $(T "no questions, use defaults" "aucune question, valeurs par défaut" "keine Fragen, Standardwerte verwenden" "sin preguntas, valores por defecto" "nessuna domanda, valori predefiniti" "sem perguntas, valores predefinidos" "без вопросов, значения по умолчанию")
  --lang en|fr|de|es|it|pt|ru $(T "language of messages" "langue des messages" "Sprache der Meldungen" "idioma de los mensajes" "lingua dei messaggi" "idioma das mensagens" "язык сообщений")

$(T "Other actions" "Autres actions" "Weitere Aktionen" "Otras acciones" "Altre azioni" "Outras ações" "Другие действия"):
  --status | --update | --backup | --restore FILE | --logs | --uninstall [--purge]
  -h, --help | --version | --about

$(T "Examples" "Exemples" "Beispiele" "Ejemplos" "Esempi" "Exemplos" "Примеры"):
  curl -fsSL https://raw.githubusercontent.com/ACL-Cloud/n8n-installer/main/install.sh | sudo bash
  sudo bash install.sh --domain n8n.example.com --email you@example.com --timezone Europe/Paris
  sudo n8n-ctl update

$(T "Need a server for it? n8n VPS from ACLClouds" "Besoin d'un serveur ? VPS n8n chez ACLClouds" "Brauchst du einen Server dafür? n8n-VPS von ACLClouds" "¿Necesitas un servidor? VPS para n8n de ACLClouds" "Ti serve un server? VPS per n8n di ACLClouds" "Precisa de um servidor? VPS para n8n da ACLClouds" "Нужен сервер? VPS для n8n от ACLClouds"): $ABOUT_URL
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
      --lang) UI_LANG=${2:?}; shift
              [[ $UI_LANG =~ ^(en|fr|de|es|it|pt|ru)$ ]] || { UI_LANG=en; die "--lang: en, fr, de, es, it, pt or ru"; } ;;
      --status|status) ACTION=status ;;
      --update|update) ACTION=update ;;
      --backup|backup) ACTION=backup ;;
      --restore|restore) ACTION=restore; RESTORE_FILE=${2:?}; shift ;;
      --logs|logs) ACTION=logs ;;
      --uninstall|uninstall) ACTION=uninstall ;;
      --purge) PURGE=1 ;;
      --about) ACTION=about ;;
      -h|--help|help) ACTION=help ;;
      *) detect_lang; die "$(T "unknown option: $1 (see --help)" "option inconnue : $1 (voir --help)" "unbekannte Option: $1 (siehe --help)" "opción desconocida: $1 (ver --help)" "opzione sconosciuta: $1 (vedi --help)" "opção desconhecida: $1 (ver --help)" "неизвестный параметр: $1 (см. --help)")" ;;
    esac
    shift
  done
  [[ $KEEP_BACKUPS =~ ^[0-9]+$ ]] || die "--keep: number expected"
}

# ------------------------------------------------------------ checks
need_root() { [[ $EUID -eq 0 ]] || die "$(T "run as root: sudo bash install.sh" "lancez en root : sudo bash install.sh" "als root ausführen: sudo bash install.sh" "ejecútalo como root: sudo bash install.sh" "esegui come root: sudo bash install.sh" "execute como root: sudo bash install.sh" "запустите от root: sudo bash install.sh")"; }

OS_ID="" OS_VER="" PKG=""
detect_os() {
  [[ -r /etc/os-release ]] || die "$(T "unsupported system (no /etc/os-release)" "système non pris en charge (pas de /etc/os-release)" "nicht unterstütztes System (kein /etc/os-release)" "sistema no compatible (sin /etc/os-release)" "sistema non supportato (manca /etc/os-release)" "sistema não suportado (sem /etc/os-release)" "система не поддерживается (нет /etc/os-release)")"
  # shellcheck disable=SC1091
  . /etc/os-release
  OS_ID=$ID OS_VER=${VERSION_ID:-}
  case $OS_ID in
    debian|ubuntu) PKG=apt ;;
    rocky|almalinux|rhel|centos|fedora) PKG=dnf ;;
    *) case " ${ID_LIKE:-} " in *" debian "*) PKG=apt ;; *" rhel "*|*" fedora "*) PKG=dnf ;; *) die "$(T "unsupported distribution: $OS_ID" "distribution non prise en charge : $OS_ID" "nicht unterstützte Distribution: $OS_ID" "distribución no compatible: $OS_ID" "distribuzione non supportata: $OS_ID" "distribuição não suportada: $OS_ID" "дистрибутив не поддерживается: $OS_ID")" ;; esac ;;
  esac
  [[ $(uname -m) =~ ^(x86_64|aarch64)$ ]] || die "$(T "n8n images exist for x86_64 and arm64 only" "les images n8n existent seulement pour x86_64 et arm64" "n8n-Images gibt es nur für x86_64 und arm64" "las imágenes de n8n solo existen para x86_64 y arm64" "le immagini di n8n esistono solo per x86_64 e arm64" "as imagens do n8n só existem para x86_64 e arm64" "образы n8n есть только для x86_64 и arm64")"
}

# A fresh VPS often runs unattended-upgrades or cloud-init apt at boot: wait for it.
wait_pkg_lock() {
  local waited=0
  # (unattended-upgrade-shutdown is an idle helper that runs forever: not matched)
  while pgrep -x 'apt|apt-get|dpkg|dnf|yum' >/dev/null 2>&1 || pgrep -f '/usr/bin/unattended-upgrade( |$)' >/dev/null 2>&1; do
    (( waited == 0 )) && say "  $(T "waiting for the system package manager to finish (automatic updates)..." "attente de la fin du gestionnaire de paquets (mises à jour automatiques)..." "warte, bis der Paketmanager fertig ist (automatische Updates)..." "esperando a que termine el gestor de paquetes (actualizaciones automáticas)..." "attendo che il gestore dei pacchetti finisca (aggiornamenti automatici)..." "a aguardar que o gestor de pacotes termine (atualizações automáticas)..." "ожидание завершения менеджера пакетов (автоматические обновления)...")"
    (( waited >= 600 )) && die "$(T "the package manager has been busy for 10 minutes" "le gestionnaire de paquets est occupé depuis 10 minutes" "der Paketmanager ist seit 10 Minuten belegt" "el gestor de paquetes lleva 10 minutos ocupado" "il gestore dei pacchetti è occupato da 10 minuti" "o gestor de pacotes está ocupado há 10 minutos" "менеджер пакетов занят уже 10 минут")"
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
  step "$(T "Checking the server" "Vérification du serveur" "Server wird geprüft" "Comprobando el servidor" "Verifica del server" "A verificar o servidor" "Проверка сервера")"
  local mem; mem=$(mem_mb)
  ok "$(T "system" "système" "System" "sistema" "sistema" "sistema" "система") : ${PRETTY_NAME:-$OS_ID $OS_VER}, $(uname -m), ${mem} MB RAM, $(disk_free_gb /) GB $(T "free disk" "de disque libre" "freier Speicherplatz" "disco libre" "disco libero" "disco livre" "свободно на диске")"
  (( $(disk_free_gb /) >= 5 )) || die "$(T "at least 5 GB of free disk space is needed" "il faut au moins 5 Go d'espace disque libre" "mindestens 5 GB freier Speicherplatz sind nötig" "se necesitan al menos 5 GB de disco libre" "servono almeno 5 GB di spazio libero su disco" "são precisos pelo menos 5 GB de disco livre" "нужно не менее 5 ГБ свободного места")"
  if (( mem < 900 )); then
    warn "$(T "n8n needs about 1 GB of RAM; this server has ${mem} MB" "n8n demande environ 1 Go de RAM ; ce serveur a ${mem} Mo" "n8n braucht etwa 1 GB RAM; dieser Server hat ${mem} MB" "n8n necesita cerca de 1 GB de RAM; este servidor tiene ${mem} MB" "n8n richiede circa 1 GB di RAM; questo server ha ${mem} MB" "o n8n precisa de cerca de 1 GB de RAM; este servidor tem ${mem} MB" "n8n нужно около 1 ГБ RAM; на этом сервере ${mem} МБ")"
  fi
  if [[ -z $SWAP_SIZE ]] && (( mem < 2000 )) && (( $(swap_mb) == 0 )); then
    if confirm "$(T "Less than 2 GB of RAM and no swap. Create a 2 GB swap file?" "Moins de 2 Go de RAM et pas de swap. Créer un fichier swap de 2 Go ?" "Weniger als 2 GB RAM und kein Swap. 2-GB-Swap-Datei anlegen?" "Menos de 2 GB de RAM y sin swap. ¿Crear un archivo swap de 2 GB?" "Meno di 2 GB di RAM e nessuno swap. Creare un file di swap da 2 GB?" "Menos de 2 GB de RAM e sem swap. Criar um ficheiro swap de 2 GB?" "Меньше 2 ГБ RAM и нет подкачки. Создать файл подкачки 2 ГБ?")"; then SWAP_SIZE=2G; fi
  fi
}

make_swap() {
  [[ -n $SWAP_SIZE ]] || return 0
  if (( $(swap_mb) > 0 )); then ok "$(T "swap already present, left as is" "swap déjà présent, inchangé" "Swap bereits vorhanden, unverändert" "swap ya presente, sin cambios" "swap già presente, lasciato com'è" "swap já presente, sem alterações" "подкачка уже есть, оставлена как есть")"; return; fi
  [[ $SWAP_SIZE =~ ^[0-9]+[GM]$ ]] || die "--swap: $(T "size like 2G or 512M" "taille du type 2G ou 512M" "Größe wie 2G oder 512M" "tamaño como 2G o 512M" "dimensione come 2G o 512M" "tamanho como 2G ou 512M" "размер вида 2G или 512M")"
  step "$(T "Creating a $SWAP_SIZE swap file" "Création d'un fichier swap de $SWAP_SIZE" "Lege eine $SWAP_SIZE-Swap-Datei an" "Creando un archivo swap de $SWAP_SIZE" "Creo un file di swap da $SWAP_SIZE" "A criar um ficheiro swap de $SWAP_SIZE" "Создание файла подкачки $SWAP_SIZE")"
  local f=/swapfile-n8n
  fallocate -l "$SWAP_SIZE" "$f" 2>/dev/null || dd if=/dev/zero of="$f" bs=1M count=$(( ${SWAP_SIZE%[GM]} * ( ${SWAP_SIZE: -1} == G ? 1024 : 1 ) )) status=none
  chmod 600 "$f"; mkswap "$f" >>"$LOG_FILE"; swapon "$f"
  grep -q "^$f " /etc/fstab || echo "$f none swap sw 0 0" >>/etc/fstab
  ok "$(T "swap active" "swap actif" "Swap aktiv" "swap activo" "swap attivo" "swap ativo" "подкачка включена") ($SWAP_SIZE)"
}

install_docker() {
  step "Docker"
  if command -v docker >/dev/null && docker compose version >/dev/null 2>&1; then
    ok "$(T "already installed" "déjà installé" "bereits installiert" "ya instalado" "già installato" "já instalado" "уже установлено") ($(docker --version | awk '{print $3}' | tr -d ,), compose $(docker compose version --short))"
  else
    command -v curl >/dev/null || pkg_install curl
    say "  $(T "installing Docker Engine from docker.com (get.docker.com)..." "installation de Docker Engine depuis docker.com (get.docker.com)..." "installiere Docker Engine von docker.com (get.docker.com)..." "instalando Docker Engine desde docker.com (get.docker.com)..." "installo Docker Engine da docker.com (get.docker.com)..." "a instalar o Docker Engine a partir de docker.com (get.docker.com)..." "установка Docker Engine с docker.com (get.docker.com)...")"
    curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
    wait_pkg_lock
    sh /tmp/get-docker.sh >>"$LOG_FILE" 2>&1
    rm -f /tmp/get-docker.sh
    ok "Docker $(docker --version | awk '{print $3}' | tr -d ,)"
  fi
  systemctl enable --now docker >>"$LOG_FILE" 2>&1 || true
  docker info >/dev/null 2>&1 || die "$(T "Docker is installed but not running (systemctl status docker)" "Docker est installé mais ne tourne pas (systemctl status docker)" "Docker ist installiert, läuft aber nicht (systemctl status docker)" "Docker está instalado pero no funciona (systemctl status docker)" "Docker è installato ma non è in esecuzione (systemctl status docker)" "O Docker está instalado mas não está a correr (systemctl status docker)" "Docker установлен, но не запущен (systemctl status docker)")"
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
  step "$(T "Settings" "Réglages" "Einstellungen" "Ajustes" "Impostazioni" "Definições" "Настройки")"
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
    ask "$(T "Domain for n8n (Enter = $def, a free name that points to this IP):" "Domaine pour n8n (Entrée = $def, un nom gratuit qui pointe vers cette IP) :" "Domain für n8n (Enter = $def, ein kostenloser Name, der auf diese IP zeigt):" "Dominio para n8n (Intro = $def, un nombre gratuito que apunta a esta IP):" "Dominio per n8n (Invio = $def, un nome gratuito che punta a questo IP):" "Domínio para o n8n (Enter = $def, um nome gratuito que aponta para este IP):" "Домен для n8n (Enter = $def, бесплатное имя, указывающее на этот IP):")" "$def"
    DOMAIN=$REPLY
  fi
  [[ $NO_PROXY -eq 1 && -z $DOMAIN ]] && DOMAIN=localhost
  [[ $DOMAIN =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$ ]] || die "$(T "invalid domain: $DOMAIN" "domaine invalide : $DOMAIN" "ungültige Domain: $DOMAIN" "dominio no válido: $DOMAIN" "dominio non valido: $DOMAIN" "domínio inválido: $DOMAIN" "недопустимый домен: $DOMAIN")"
  DOMAIN=${DOMAIN,,}

  if (( ! NO_PROXY )) && [[ $DOMAIN != *.sslip.io && $DOMAIN != *.nip.io && -n $ip ]]; then
    local resolved
    resolved=$(getent ahostsv4 "$DOMAIN" 2>/dev/null | awk '{print $1; exit}') || true
    if [[ -z $resolved ]]; then
      warn "$(T "$DOMAIN does not resolve yet. Create an A record to $ip, HTTPS starts once it does." "$DOMAIN ne résout pas encore. Créez un enregistrement A vers $ip, le HTTPS démarre dès qu'il résout." "$DOMAIN löst noch nicht auf. Lege einen A-Eintrag auf $ip an, HTTPS startet, sobald er auflöst." "$DOMAIN aún no resuelve. Crea un registro A hacia $ip, el HTTPS arranca en cuanto resuelva." "$DOMAIN non risolve ancora. Crea un record A verso $ip, l'HTTPS parte appena risolve." "$DOMAIN ainda não resolve. Crie um registo A para $ip, o HTTPS arranca assim que resolver." "$DOMAIN пока не резолвится. Создайте A-запись на $ip, HTTPS заработает, как только она появится.")"
    elif [[ $resolved != "$ip" ]]; then
      warn "$(T "$DOMAIN points to $resolved, this server is $ip (fine behind a CDN proxy, otherwise fix the A record)" "$DOMAIN pointe vers $resolved, ce serveur est $ip (normal derrière un proxy CDN, sinon corrigez l'enregistrement A)" "$DOMAIN zeigt auf $resolved, dieser Server ist $ip (in Ordnung hinter einem CDN-Proxy, sonst den A-Eintrag korrigieren)" "$DOMAIN apunta a $resolved, este servidor es $ip (bien detrás de un proxy CDN, si no corrige el registro A)" "$DOMAIN punta a $resolved, questo server è $ip (va bene dietro un proxy CDN, altrimenti correggi il record A)" "$DOMAIN aponta para $resolved, este servidor é $ip (correto atrás de um proxy CDN, caso contrário corrija o registo A)" "$DOMAIN указывает на $resolved, этот сервер — $ip (нормально за CDN-прокси, иначе исправьте A-запись)")"
    else
      ok "$DOMAIN → $ip"
    fi
  fi

  if [[ -z $TZ_NAME ]]; then
    TZ_NAME=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone 2>/dev/null || echo UTC)
    [[ -n $TZ_NAME ]] || TZ_NAME=UTC
  fi
  [[ -e /usr/share/zoneinfo/$TZ_NAME ]] || warn "$(T "unknown timezone $TZ_NAME" "fuseau inconnu $TZ_NAME" "unbekannte Zeitzone $TZ_NAME" "zona horaria desconocida $TZ_NAME" "fuso orario sconosciuto $TZ_NAME" "fuso horário desconhecido $TZ_NAME" "неизвестный часовой пояс $TZ_NAME")"

  [[ -n $N8N_VERSION ]] || N8N_VERSION=$(latest_n8n)
  ok "n8n $N8N_VERSION, $(T "database" "base" "Datenbank" "base de datos" "database" "base de dados" "база данных") $( ((USE_POSTGRES)) && echo "PostgreSQL 18" || echo SQLite), $(T "timezone" "fuseau" "Zeitzone" "zona horaria" "fuso orario" "fuso horário" "часовой пояс") $TZ_NAME"
  ok "URL : $( ((NO_PROXY)) && echo "http://127.0.0.1:5678 ($(T "your proxy" "votre proxy" "dein Proxy" "tu proxy" "il tuo proxy" "o seu proxy" "ваш прокси"))" || echo "https://$DOMAIN")"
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
  step "$(T "HTTPS reverse proxy (Caddy)" "Proxy inverse HTTPS (Caddy)" "HTTPS-Reverse-Proxy (Caddy)" "Proxy inverso HTTPS (Caddy)" "Reverse proxy HTTPS (Caddy)" "Proxy inverso HTTPS (Caddy)" "Обратный прокси HTTPS (Caddy)")"
  docker network inspect "$EDGE_NET" >/dev/null 2>&1 || docker network create "$EDGE_NET" >>"$LOG_FILE"
  if [[ -z $(docker ps -q -f name='^edge-caddy$') ]]; then
    local p
    for p in 80 443; do
      local who; who=$(port_owner "$p")
      [[ -z $who ]] || die "$(T "port $p is already used by '$who'. Stop it, or re-run with --no-proxy and point your own proxy to 127.0.0.1:5678" "le port $p est déjà utilisé par « $who ». Arrêtez-le, ou relancez avec --no-proxy et pointez votre proxy vers 127.0.0.1:5678" "Port $p wird bereits von '$who' genutzt. Beende ihn oder starte erneut mit --no-proxy und richte deinen eigenen Proxy auf 127.0.0.1:5678" "el puerto $p ya lo usa '$who'. Detenlo, o vuelve a ejecutar con --no-proxy y apunta tu propio proxy a 127.0.0.1:5678" "la porta $p è già usata da '$who'. Fermalo, oppure esegui di nuovo con --no-proxy e punta il tuo proxy su 127.0.0.1:5678" "a porta $p já está a ser usada por '$who'. Pare-o, ou execute novamente com --no-proxy e aponte o seu proxy para 127.0.0.1:5678" "порт $p уже занят '$who'. Остановите его или запустите снова с --no-proxy и направьте свой прокси на 127.0.0.1:5678")"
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
    if awk -v d="$DOMAIN" '$1 == d || $1 == d"," {found = 1} END {exit !found}' "$other"; then die "$(T "$DOMAIN is already used by $other: choose another --domain" "$DOMAIN est déjà utilisé par $other : choisissez un autre --domain" "$DOMAIN wird bereits von $other genutzt: wähle eine andere --domain" "$DOMAIN ya lo usa $other: elige otro --domain" "$DOMAIN è già usato da $other: scegli un altro --domain" "$DOMAIN já é usado por $other: escolha outro --domain" "$DOMAIN уже использует $other: выберите другой --domain")"; fi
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
    die "$(T "the Caddy configuration is invalid, your site file was removed (see $LOG_FILE)" "la configuration Caddy est invalide, votre fichier de site a été retiré (voir $LOG_FILE)" "die Caddy-Konfiguration ist ungültig, deine Site-Datei wurde entfernt (siehe $LOG_FILE)" "la configuración de Caddy no es válida, se ha quitado tu archivo de sitio (ver $LOG_FILE)" "la configurazione di Caddy non è valida, il file del tuo sito è stato rimosso (vedi $LOG_FILE)" "a configuração do Caddy é inválida, o ficheiro do seu site foi removido (ver $LOG_FILE)" "конфигурация Caddy недействительна, файл вашего сайта удалён (см. $LOG_FILE)")"
  fi
  if [[ $(docker inspect -f '{{.State.Running}} {{.State.Restarting}}' edge-caddy 2>/dev/null) == "true false" ]]; then
    docker exec edge-caddy caddy reload --config /etc/caddy/Caddyfile >>"$LOG_FILE" 2>&1 || docker restart edge-caddy >>"$LOG_FILE"
  else
    docker restart edge-caddy >>"$LOG_FILE"
  fi
  ok "$(T "Caddy answers on ports 80 and 443" "Caddy répond sur les ports 80 et 443" "Caddy antwortet auf den Ports 80 und 443" "Caddy responde en los puertos 80 y 443" "Caddy risponde sulle porte 80 e 443" "O Caddy responde nas portas 80 e 443" "Caddy отвечает на портах 80 и 443")"
  open_firewall
}

open_firewall() {
  if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
    { ufw allow 80/tcp; ufw allow 443/tcp; ufw allow 443/udp; } >>"$LOG_FILE"
    ok "UFW : 80, 443 $(T "open" "ouverts" "offen" "abierto" "aperto" "aberto" "открыт")"
  elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd -q --permanent --add-service=http --add-service=https; firewall-cmd -q --reload
    ok "firewalld : http, https $(T "open" "ouverts" "offen" "abierto" "aperto" "aberto" "открыт")"
  fi
}

start_stack() {
  step "$(T "Starting n8n" "Démarrage de n8n" "Starte n8n" "Iniciando n8n" "Avvio di n8n" "A iniciar o n8n" "Запуск n8n")"
  say "  $(T "pulling images (first time: 1 to 3 minutes)..." "téléchargement des images (la première fois : 1 à 3 minutes)..." "lade Images herunter (beim ersten Mal 1 bis 3 Minuten)..." "descargando imágenes (la primera vez: de 1 a 3 minutos)..." "scarico le immagini (la prima volta: da 1 a 3 minuti)..." "a transferir as imagens (da primeira vez: 1 a 3 minutos)..." "загрузка образов (в первый раз: от 1 до 3 минут)...")"
  (cd "$N8N_DIR" && docker compose pull -q >>"$LOG_FILE" 2>&1 && docker compose up -d --remove-orphans >>"$LOG_FILE" 2>&1)
  wait_healthy
}

wait_healthy() {
  local _
  for _ in $(seq 1 90); do
    if curl -fsS --max-time 3 http://127.0.0.1:5678/healthz >/dev/null 2>&1; then
      ok "$(T "n8n is up" "n8n répond" "n8n läuft" "n8n está en marcha" "n8n è attivo" "o n8n está a funcionar" "n8n работает")"
      return 0
    fi
    sleep 2
  done
  (cd "$N8N_DIR" && docker compose logs --tail 40 n8n) || true
  die "$(T "n8n did not start in 3 minutes (logs above)" "n8n n'a pas démarré en 3 minutes (journaux ci-dessus)" "n8n ist in 3 Minuten nicht gestartet (Logs oben)" "n8n no arrancó en 3 minutos (registros arriba)" "n8n non è partito in 3 minuti (log sopra)" "o n8n não arrancou em 3 minutos (registos acima)" "n8n не запустился за 3 минуты (журналы выше)")"
}

check_https() {
  (( NO_PROXY )) && return 0
  local _ code
  for _ in $(seq 1 30); do
    code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 8 "https://$DOMAIN/healthz" 2>/dev/null) || code=000
    if [[ $code == 200 ]]; then ok "HTTPS : https://$DOMAIN"; return 0; fi
    sleep 4
  done
  warn "$(T "HTTPS is not answering yet. Check that $DOMAIN points here and ports 80/443 are open at your provider: docker logs edge-caddy" "le HTTPS ne répond pas encore. Vérifiez que $DOMAIN pointe ici et que les ports 80/443 sont ouverts chez votre hébergeur : docker logs edge-caddy" "HTTPS antwortet noch nicht. Prüfe, ob $DOMAIN hierher zeigt und die Ports 80/443 bei deinem Anbieter offen sind: docker logs edge-caddy" "HTTPS aún no responde. Comprueba que $DOMAIN apunta aquí y que los puertos 80/443 están abiertos en tu proveedor: docker logs edge-caddy" "HTTPS non risponde ancora. Verifica che $DOMAIN punti qui e che le porte 80/443 siano aperte presso il tuo provider: docker logs edge-caddy" "O HTTPS ainda não responde. Verifique que $DOMAIN aponta para aqui e que as portas 80/443 estão abertas no seu fornecedor: docker logs edge-caddy" "HTTPS пока не отвечает. Проверьте, что $DOMAIN указывает сюда и порты 80/443 открыты у провайдера: docker logs edge-caddy")"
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
  step "$(T "Daily backups" "Sauvegardes quotidiennes" "Tägliche Backups" "Copias diarias" "Backup giornalieri" "Cópias diárias" "Ежедневные резервные копии")"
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
  ok "$(T "every night at ~03:15, kept $KEEP_BACKUPS days, in $BACKUP_DIR" "chaque nuit vers 03:15, gardées $KEEP_BACKUPS jours, dans $BACKUP_DIR" "jede Nacht gegen 03:15, $KEEP_BACKUPS Tage aufbewahrt, in $BACKUP_DIR" "cada noche hacia las 03:15, se conservan $KEEP_BACKUPS días, en $BACKUP_DIR" "ogni notte verso le 03:15, conservati $KEEP_BACKUPS giorni, in $BACKUP_DIR" "todas as noites por volta das 03:15, mantidas $KEEP_BACKUPS dias, em $BACKUP_DIR" "каждую ночь около 03:15, хранятся $KEEP_BACKUPS дн., в $BACKUP_DIR")"
}

# ------------------------------------------------------------ actions
require_installed() { [[ -f $N8N_DIR/compose.yml ]] || die "$(T "n8n is not installed here ($N8N_DIR missing)" "n8n n'est pas installé ici ($N8N_DIR absent)" "n8n ist hier nicht installiert ($N8N_DIR fehlt)" "n8n no está instalado aquí (falta $N8N_DIR)" "n8n non è installato qui ($N8N_DIR assente)" "o n8n não está instalado aqui ($N8N_DIR em falta)" "n8n здесь не установлен (нет $N8N_DIR)")"; }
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
    rm -rf "$ex"; warn "$(T "JSON export skipped (see $LOG_FILE)" "export JSON ignoré (voir $LOG_FILE)" "JSON-Export übersprungen (siehe $LOG_FILE)" "exportación JSON omitida (ver $LOG_FILE)" "esportazione JSON saltata (vedi $LOG_FILE)" "exportação JSON ignorada (ver $LOG_FILE)" "экспорт JSON пропущен (см. $LOG_FILE)")"
  fi
  cat "$exlog" >>"$LOG_FILE"; rm -f "$exlog"
  # The n8n home volume: encryption key file, SQLite database if used, binary data.
  docker image inspect alpine:3 >/dev/null 2>&1 || docker pull -q alpine:3 >>"$LOG_FILE" 2>&1
  docker run --rm -v n8n_n8n-data:/data:ro alpine:3 tar -C /data -cf - . >"$tmp/n8n-home.tar"
  tar -C "$tmp" -czf "$out" .
  chmod 600 "$out"; rm -rf "$tmp"
  ok "$(T "backup" "sauvegarde" "Backup" "copia" "backup" "cópia" "резервная копия") : $out ($(du -h "$out" | cut -f1))"
  # rotation
  find "$BACKUP_DIR" -maxdepth 1 -name 'n8n-*.tar.gz' -printf '%T@ %p\n' | sort -rn | tail -n +"$((KEEP_BACKUPS + 1))" | cut -d' ' -f2- | xargs -r rm -f
}

do_restore() {
  require_installed
  [[ -f $RESTORE_FILE ]] || die "$(T "file not found: $RESTORE_FILE" "fichier introuvable : $RESTORE_FILE" "Datei nicht gefunden: $RESTORE_FILE" "archivo no encontrado: $RESTORE_FILE" "file non trovato: $RESTORE_FILE" "ficheiro não encontrado: $RESTORE_FILE" "файл не найден: $RESTORE_FILE")"
  confirm "$(T "Replace the current n8n data with $RESTORE_FILE? A backup of the current state is made first." "Remplacer les données n8n actuelles par $RESTORE_FILE ? Une sauvegarde de l'état actuel est faite avant." "Die aktuellen n8n-Daten durch $RESTORE_FILE ersetzen? Vorher wird ein Backup des aktuellen Stands erstellt." "¿Sustituir los datos actuales de n8n por $RESTORE_FILE? Antes se hace una copia del estado actual." "Sostituire i dati attuali di n8n con $RESTORE_FILE? Prima viene fatto un backup dello stato attuale." "Substituir os dados atuais do n8n por $RESTORE_FILE? Antes é feita uma cópia do estado atual." "Заменить текущие данные n8n на $RESTORE_FILE? Сначала будет сделана копия текущего состояния.")" || exit 0
  KEEP_BACKUPS=1000 do_backup
  local tmp; tmp=$(mktemp -d)
  tar -C "$tmp" -xzf "$RESTORE_FILE"
  [[ -f $tmp/.env ]] || die "$(T "not an n8n-installer backup" "ce n'est pas une sauvegarde n8n-installer" "kein Backup von n8n-installer" "no es una copia de n8n-installer" "non è un backup di n8n-installer" "não é uma cópia do n8n-installer" "это не резервная копия n8n-installer")"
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
  ok "$(T "restored" "restauré" "wiederhergestellt" "restaurado" "ripristinato" "restaurado" "восстановлено")"
}

do_update() {
  require_installed
  local cur new
  cur=$(sed -n 's/^N8N_VERSION=//p' "$N8N_DIR/.env")
  new=${N8N_VERSION:-$(latest_n8n)}
  step "n8n $cur → $new"
  if [[ $cur == "$new" ]]; then ok "$(T "already up to date" "déjà à jour" "bereits aktuell" "ya actualizado" "già aggiornato" "já atualizado" "уже актуально")"; fi
  KEEP_BACKUPS=${KEEP_BACKUPS} do_backup
  sed -i "s/^N8N_VERSION=.*/N8N_VERSION=$new/" "$N8N_DIR/.env"
  dc pull -q >>"$LOG_FILE" 2>&1
  dc up -d --remove-orphans >>"$LOG_FILE" 2>&1
  wait_healthy
  [[ -f $EDGE_DIR/compose.yml ]] && (cd "$EDGE_DIR" && docker compose pull -q >>"$LOG_FILE" 2>&1 && docker compose up -d >>"$LOG_FILE" 2>&1)
  docker image prune -f >>"$LOG_FILE" 2>&1 || true
  ok "$(T "n8n is now $new (the previous state is in $BACKUP_DIR)" "n8n est maintenant en $new (l'état précédent est dans $BACKUP_DIR)" "n8n ist jetzt $new (der vorherige Stand liegt in $BACKUP_DIR)" "n8n está ahora en $new (el estado anterior está en $BACKUP_DIR)" "n8n ora è $new (lo stato precedente è in $BACKUP_DIR)" "o n8n está agora na versão $new (o estado anterior está em $BACKUP_DIR)" "n8n теперь $new (прежнее состояние в $BACKUP_DIR)")"
}

do_status() {
  require_installed
  local host ver
  host=$(sed -n 's/^N8N_HOST=//p' "$N8N_DIR/.env"); ver=$(sed -n 's/^N8N_VERSION=//p' "$N8N_DIR/.env")
  printf '%sn8n%s %s  https://%s\n\n' "$B" "$N" "$ver" "$host"
  dc ps --format 'table {{.Service}}\t{{.Status}}'
  docker ps --filter name=edge-caddy --format 'table {{.Names}}\t{{.Status}}' | tail -n +2
  echo
  if curl -fsS --max-time 3 http://127.0.0.1:5678/healthz >/dev/null 2>&1; then ok "healthz 200"; else warn "healthz $(T "not answering" "ne répond pas" "antwortet nicht" "no responde" "non risponde" "não responde" "не отвечает")"; fi
  local last="" f
  for f in "$BACKUP_DIR"/n8n-*.tar.gz; do [[ -f $f && ( -z $last || $f -nt $last ) ]] && last=$f; done
  ok "$(T "last backup" "dernière sauvegarde" "letztes Backup" "última copia" "ultimo backup" "última cópia" "последняя копия") : ${last:-$(T none aucune)}"
  ok "$(T "disk free" "disque libre" "Festplatte frei" "disco libre" "disco libero" "disco livre" "свободно на диске") : $(disk_free_gb /) GB, RAM $(free -m | awk '/Mem:/ {print $3"/"$2" MB"}')"
}

do_uninstall() {
  require_installed
  if (( PURGE )); then
    confirm "$(T "Delete n8n AND all its data (workflows, credentials, database)? Backups in $BACKUP_DIR are kept." "Supprimer n8n ET toutes ses données (workflows, identifiants, base) ? Les sauvegardes dans $BACKUP_DIR sont gardées." "n8n UND alle Daten (Workflows, Zugangsdaten, Datenbank) löschen? Backups in $BACKUP_DIR bleiben erhalten." "¿Borrar n8n Y todos sus datos (flujos, credenciales, base de datos)? Las copias de $BACKUP_DIR se conservan." "Eliminare n8n E tutti i suoi dati (workflow, credenziali, database)? I backup in $BACKUP_DIR vengono conservati." "Apagar o n8n E todos os seus dados (fluxos, credenciais, base de dados)? As cópias em $BACKUP_DIR são mantidas." "Удалить n8n И все его данные (воркфлоу, учётные данные, базу)? Копии в $BACKUP_DIR сохранятся.")" || exit 0
    do_backup
  else
    confirm "$(T "Stop and remove the n8n containers? Data volumes are kept (add --purge to delete them)." "Arrêter et supprimer les conteneurs n8n ? Les volumes de données sont gardés (ajoutez --purge pour les supprimer)." "n8n-Container stoppen und entfernen? Datenvolumes bleiben erhalten (--purge löscht sie)." "¿Detener y quitar los contenedores de n8n? Se conservan los volúmenes de datos (añade --purge para borrarlos)." "Fermare e rimuovere i container di n8n? I volumi dei dati vengono conservati (aggiungi --purge per eliminarli)." "Parar e remover os contentores do n8n? Os volumes de dados são mantidos (adicione --purge para os apagar)." "Остановить и удалить контейнеры n8n? Тома с данными сохранятся (добавьте --purge, чтобы удалить их).")" || exit 0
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
  ok "$(T "n8n removed" "n8n supprimé" "n8n entfernt" "n8n eliminado" "n8n rimosso" "n8n removido" "n8n удалён")$( ((PURGE)) || T " (data volumes kept)" " (volumes de données gardés)" " (Datenvolumes erhalten)" " (volúmenes de datos conservados)" " (volumi dei dati conservati)" " (volumes de dados mantidos)" " (тома с данными сохранены)")"
}

report() {
  local url="https://$DOMAIN"; (( NO_PROXY )) && url="http://127.0.0.1:5678"
  cat <<EOF

${B}$(T "n8n is ready" "n8n est prêt" "n8n ist bereit" "n8n está listo" "n8n è pronto" "o n8n está pronto" "n8n готов")${N}

  ${B}$url${N}
  $(T "Open it and create the owner account (the first account becomes the owner)." "Ouvrez-le et créez le compte propriétaire (le premier compte créé est le propriétaire)." "Öffne es und lege das Owner-Konto an (das erste Konto wird Owner)." "Ábrelo y crea la cuenta de propietario (la primera cuenta pasa a ser la propietaria)." "Aprilo e crea l'account proprietario (il primo account diventa il proprietario)." "Abra-o e crie a conta de proprietário (a primeira conta torna-se a proprietária)." "Откройте его и создайте аккаунт владельца (первый аккаунт становится владельцем).")

  $(pad "$(T "Files" "Fichiers" "Dateien" "Archivos" "File" "Ficheiros" "Файлы")")$N8N_DIR  ($(T ".env holds your encryption key: keep a copy" ".env contient votre clé de chiffrement : gardez-en une copie" ".env enthält deinen Verschlüsselungsschlüssel: bewahre eine Kopie auf" ".env contiene tu clave de cifrado: guarda una copia" ".env contiene la tua chiave di cifratura: conservane una copia" ".env contém a sua chave de encriptação: guarde uma cópia" ".env хранит ваш ключ шифрования: сохраните копию"))
  $(pad "$(T "Backups" "Sauvegardes" "Backups" "Copias" "Backup" "Cópias" "Резервные копии")")$BACKUP_DIR
  $(pad "$(T "Shared files" "Fichiers partagés" "Geteilte Dateien" "Archivos compartidos" "File condivisi" "Ficheiros partilhados" "Общие файлы")")$N8N_DIR/files → /files $(T "inside n8n" "dans n8n" "in n8n" "dentro de n8n" "dentro n8n" "dentro do n8n" "внутри n8n")
  $(pad "$(T "Log" "Journal" "Protokoll" "Registro" "Log" "Registo" "Журнал")")$LOG_FILE

  n8n-ctl status | update | backup | restore FILE | logs | uninstall

  ${D}$(T "Add local AI models to your workflows" "Ajoutez des modèles d'IA locaux à vos workflows" "Lokale KI-Modelle in deine Workflows einbauen" "Añade modelos de IA locales a tus flujos" "Aggiungi modelli di IA locali ai tuoi workflow" "Adicione modelos de IA locais aos seus fluxos" "Добавьте локальные модели ИИ в свои воркфлоу") : https://github.com/ACL-Cloud/ai-vps-installer${N}
EOF
}

main() {
  parse_args "$@"
  detect_lang
  case $ACTION in
    help) usage; exit 0 ;;
    about) echo "n8n-installer $SCRIPT_VERSION - $REPO_URL"; echo "$(T "Made by ACLClouds" "Fait par ACLClouds" "Von ACLClouds" "Hecho por ACLClouds" "Fatto da ACLClouds" "Feito pela ACLClouds" "Сделано ACLClouds") - $ABOUT_URL"; exit 0 ;;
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
