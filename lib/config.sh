# DentalOS Server Setup — configuration (schema version 1). SOURCED. Contract: docs/configuration.md.
#
# A configuration file holds NO secret: `KEY=value` lines, PARSED (never executed, never sourced). Unknown
# keys, unsafe characters or an unsupported DSS_CONFIG_VERSION stop the run (exit 2). Lists are
# comma-separated. Secrets (Tailscale auth key, admin console password) are asked for at the terminal or read
# from a mode-600 file whose PATH is given (TAILSCALE_AUTHKEY_FILE), never from the configuration itself.

# shellcheck shell=bash
DSS_CONFIG_VERSION_SUPPORTED=1

DSS_SERVER_KEYS="DSS_CONFIG_VERSION SERVER_NAME TIMEZONE NTP_SERVERS ADMIN_USER ADMIN_PUBKEY_FILE ADMIN_SET_PASSWORD
TECH_USERS UPDATE_POLICY SECURITY_UPDATES_AUTO LAN_SUBNETS LAN_INTERFACE SERVER_LAN_IP SSH_PORT SSH_DISABLE_PASSWORD
SSH_ALLOW_GROUPS SSH_FROM SSH_AUTO_CONFIRM FAIL2BAN FIREWALL FIREWALL_ACTIVATION FIREWALL_ENABLE_ON_SHARED FIREWALL_AUTO_CONFIRM TAILSCALE TAILSCALE_HOSTNAME TAILSCALE_TAGS
TAILSCALE_AUTHKEY_FILE TAILSCALE_ACCEPT_DNS TAILNET_NAME EXTERNAL_DISK_UUID BACKUP_MOUNT RETENTION_DAYS DISK_WARN_PCT
DISK_CRIT_PCT JOURNAL_MAX_USE APPS WAIT_ADDRESSES_TIMEOUT PORT_POOL SUBNET_POOL HTTPS_PROXY NO_PROXY"

DSS_APP_KEYS="APP_ID APP_KIND APP_USER APP_DESCRIPTION SSH_PUBKEY_FILE SSH_FROM MEMORY_MAX CPU_QUOTA TASKS_MAX
PORT_BASE SUBNET_PREFIX EXPOSE BIND_ADDRESSES TAILSCALE_SERVICE BACKEND_PORT BACKUP_DAILY_GB DISK_BUDGET_GB
DOCKER_POOL BACKUP_EXEMPT"

dss_known_key() { local k; for k in $2; do [ "$k" = "$1" ] && return 0; done; return 1; }

# dss_parse_kv <file> <prefix> <keys>: sets <prefix><KEY> for every line. Never executes the file.
dss_parse_kv() {
  local f=$1 pfx=$2 keys=$3 n=0 line key val mode
  [ -f "$f" ] || usage_die "configuration introuvable : $f"
  mode=$(stat -c %a "$f" 2>/dev/null || echo 644)
  case "$mode" in 600 | 640 | 644 | 400 | 440 | 444) ;; *) usage_die "$f : permissions $mode (attendu 644 ou 600, jamais modifiable par d'autres)" ;; esac
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1)); line=${line%$'\r'}
    case "$line" in '' | '#'*) continue ;; esac
    [[ "$line" == *=* ]] || usage_die "$f ligne $n : « CLÉ=valeur » attendu"
    key=${line%%=*}; val=${line#*=}
    dss_known_key "$key" "$keys" || usage_die "$f ligne $n : clé inconnue « $key »"
    dss_safe_value "$val" || usage_die "$f ligne $n : valeur de $key avec des caractères interdits (\$ \` \" ' \ ; | & < >)"
    printf -v "$pfx$key" '%s' "$val"
  done < "$f"
}

# ---- Server configuration --------------------------------------------------------------------------------
dss_server_defaults() {
  : "${CFG_DSS_CONFIG_VERSION:=1}" "${CFG_SERVER_NAME:=}" "${CFG_TIMEZONE:=Africa/Casablanca}" "${CFG_NTP_SERVERS:=}"
  : "${CFG_ADMIN_USER:=dentalos-admin}" "${CFG_ADMIN_PUBKEY_FILE:=}" "${CFG_ADMIN_SET_PASSWORD:=ask}" "${CFG_TECH_USERS:=}"
  : "${CFG_UPDATE_POLICY:=auto}" "${CFG_SECURITY_UPDATES_AUTO:=1}"
  : "${CFG_LAN_SUBNETS:=}" "${CFG_LAN_INTERFACE:=}" "${CFG_SERVER_LAN_IP:=}"
  : "${CFG_SSH_PORT:=22}" "${CFG_SSH_DISABLE_PASSWORD:=1}" "${CFG_SSH_ALLOW_GROUPS:=0}" "${CFG_SSH_FROM:=lan,tailscale}"
  : "${CFG_SSH_AUTO_CONFIRM:=0}" "${CFG_FIREWALL_AUTO_CONFIRM:=0}"
  : "${CFG_FAIL2BAN:=1}" "${CFG_FIREWALL:=ufw}" "${CFG_FIREWALL_ACTIVATION:=after-acceptance}" "${CFG_FIREWALL_ENABLE_ON_SHARED:=0}"
  : "${CFG_TAILSCALE:=install}" "${CFG_TAILSCALE_HOSTNAME:=}" "${CFG_TAILSCALE_TAGS:=}" "${CFG_TAILSCALE_AUTHKEY_FILE:=}"
  : "${CFG_TAILSCALE_ACCEPT_DNS:=0}" "${CFG_TAILNET_NAME:=}"
  : "${CFG_EXTERNAL_DISK_UUID:=}" "${CFG_BACKUP_MOUNT:=/mnt/dentalos-backup}" "${CFG_RETENTION_DAYS:=90}"
  : "${CFG_DISK_WARN_PCT:=80}" "${CFG_DISK_CRIT_PCT:=90}" "${CFG_JOURNAL_MAX_USE:=1G}"
  : "${CFG_APPS:=}" "${CFG_WAIT_ADDRESSES_TIMEOUT:=120}"
  : "${CFG_PORT_POOL:=61000-64900}" "${CFG_SUBNET_POOL:=10.249.64-10.249.250}"
  : "${CFG_HTTPS_PROXY:=}" "${CFG_NO_PROXY:=}"
}

dss_bool() { case "$1" in 0 | 1) return 0 ;; *) return 1 ;; esac; }

dss_server_validate() {
  [ "$CFG_DSS_CONFIG_VERSION" = "$DSS_CONFIG_VERSION_SUPPORTED" ] || usage_die "DSS_CONFIG_VERSION=$CFG_DSS_CONFIG_VERSION non pris en charge (attendu $DSS_CONFIG_VERSION_SUPPORTED)"
  [ -z "$CFG_SERVER_NAME" ] || [[ "$CFG_SERVER_NAME" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || usage_die "SERVER_NAME : nom d'hôte (a-z, 0-9, -)"
  [[ "$CFG_TIMEZONE" =~ ^[A-Za-z_]+(/[A-Za-z0-9_+-]+){0,2}$ ]] || usage_die "TIMEZONE invalide"
  dss_valid_user "$CFG_ADMIN_USER" || usage_die "ADMIN_USER invalide"
  case "$CFG_ADMIN_SET_PASSWORD" in ask | keep | 0) ;; *) usage_die "ADMIN_SET_PASSWORD : ask, keep ou 0" ;; esac
  case "$CFG_UPDATE_POLICY" in auto | full | security | none) ;; *) usage_die "UPDATE_POLICY : auto, full, security ou none" ;; esac
  local b; for b in SECURITY_UPDATES_AUTO SSH_DISABLE_PASSWORD SSH_ALLOW_GROUPS SSH_AUTO_CONFIRM FAIL2BAN FIREWALL_ENABLE_ON_SHARED FIREWALL_AUTO_CONFIRM TAILSCALE_ACCEPT_DNS; do
    local v="CFG_$b"; dss_bool "${!v}" || usage_die "$b vaut 0 ou 1"
  done
  local c; for c in ${CFG_LAN_SUBNETS//,/ }; do valid_cidr "$c" && [[ "$c" == */* ]] || usage_die "LAN_SUBNETS : réseau CIDR attendu ($c)"; done
  [ -z "$CFG_SERVER_LAN_IP" ] || { valid_cidr "$CFG_SERVER_LAN_IP" && [[ "$CFG_SERVER_LAN_IP" != */* ]]; } || usage_die "SERVER_LAN_IP : adresse IPv4"
  [ -z "$CFG_LAN_INTERFACE" ] || [[ "$CFG_LAN_INTERFACE" =~ ^[a-zA-Z0-9._-]{1,15}$ ]] || usage_die "LAN_INTERFACE invalide"
  [[ "$CFG_SSH_PORT" =~ ^[0-9]{1,5}$ ]] && [ "$CFG_SSH_PORT" -ge 1 ] && [ "$CFG_SSH_PORT" -le 65535 ] || usage_die "SSH_PORT invalide"
  local s; for s in ${CFG_SSH_FROM//,/ }; do case "$s" in lan | tailscale | any) ;; *) valid_cidr "$s" || usage_die "SSH_FROM : lan, tailscale, any ou CIDR ($s)" ;; esac; done
  case "$CFG_FIREWALL" in ufw | skip) ;; *) usage_die "FIREWALL : ufw ou skip" ;; esac
  case "$CFG_FIREWALL_ACTIVATION" in after-acceptance | during-setup) ;; *) usage_die "FIREWALL_ACTIVATION : after-acceptance ou during-setup" ;; esac
  case "$CFG_TAILSCALE" in install | skip) ;; *) usage_die "TAILSCALE : install ou skip" ;; esac
  [ -z "$CFG_TAILSCALE_HOSTNAME" ] || [[ "$CFG_TAILSCALE_HOSTNAME" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || usage_die "TAILSCALE_HOSTNAME invalide"
  local t; for t in ${CFG_TAILSCALE_TAGS//,/ }; do [[ "$t" =~ ^tag:[a-z0-9-]{1,60}$ ]] || usage_die "TAILSCALE_TAGS : tag:<nom> ($t)"; done
  [ -z "$CFG_TAILSCALE_AUTHKEY_FILE" ] || [[ "$CFG_TAILSCALE_AUTHKEY_FILE" == /* ]] || usage_die "TAILSCALE_AUTHKEY_FILE : chemin absolu (fichier 600), jamais la clé elle-même"
  [ -z "$CFG_TAILNET_NAME" ] || [[ "$CFG_TAILNET_NAME" =~ ^[a-z0-9-]+\.ts\.net$ ]] || usage_die "TAILNET_NAME : <nom>.ts.net"
  [ -z "$CFG_EXTERNAL_DISK_UUID" ] || [[ "$CFG_EXTERNAL_DISK_UUID" =~ ^[0-9A-Fa-f-]{8,36}$ ]] || usage_die "EXTERNAL_DISK_UUID invalide"
  [[ "$CFG_BACKUP_MOUNT" =~ ^/(mnt|media|srv)/[a-z0-9._-]+$ ]] || usage_die "BACKUP_MOUNT : /mnt/<nom>, /media/<nom> ou /srv/<nom>"
  [[ "$CFG_RETENTION_DAYS" =~ ^[0-9]{1,4}$ ]] || usage_die "RETENTION_DAYS : nombre de jours"
  [[ "$CFG_DISK_WARN_PCT" =~ ^[0-9]{2}$ ]] && [[ "$CFG_DISK_CRIT_PCT" =~ ^[0-9]{2}$ ]] && [ "$CFG_DISK_WARN_PCT" -lt "$CFG_DISK_CRIT_PCT" ] || usage_die "DISK_WARN_PCT < DISK_CRIT_PCT (pourcentages)"
  [[ "$CFG_JOURNAL_MAX_USE" =~ ^[0-9]+[MG]$ ]] || usage_die "JOURNAL_MAX_USE : ex. 1G"
  [[ "$CFG_WAIT_ADDRESSES_TIMEOUT" =~ ^[0-9]{1,3}$ ]] && [ "$CFG_WAIT_ADDRESSES_TIMEOUT" -le 300 ] || usage_die "WAIT_ADDRESSES_TIMEOUT : 0 à 300 s"
  [[ "$CFG_PORT_POOL" =~ ^([0-9]{4,5})-([0-9]{4,5})$ ]] && [ "${BASH_REMATCH[1]}" -ge 1100 ] && [ "${BASH_REMATCH[2]}" -le 65400 ] \
    && [ $(( BASH_REMATCH[1] % 100 )) -eq 0 ] || usage_die "PORT_POOL : <début>-<fin>, multiples de 100, dans 1100-65400"
  [[ "$CFG_SUBNET_POOL" =~ ^10\.([0-9]{1,3})\.([0-9]{1,3})-10\.([0-9]{1,3})\.([0-9]{1,3})$ ]] && [ "${BASH_REMATCH[1]}" = "${BASH_REMATCH[3]}" ] \
    || usage_die "SUBNET_POOL : 10.x.a-10.x.b (même second octet)"
  # Optional outbound proxy (P5-D8: direct HTTPS by default). No credentials in the configuration (no « @ »).
  [ -z "$CFG_HTTPS_PROXY" ] || { [[ "$CFG_HTTPS_PROXY" =~ ^https?://[A-Za-z0-9.-]+:([0-9]{1,5})/?$ ]] && [ "${BASH_REMATCH[1]}" -ge 1 ] && [ "${BASH_REMATCH[1]}" -le 65535 ]; } \
    || usage_die "HTTPS_PROXY : http://<hôte>:<port> (sans identifiants)"
  [[ "$CFG_NO_PROXY" =~ ^[A-Za-z0-9.,/:*-]*$ ]] || usage_die "NO_PROXY : liste d'hôtes, domaines ou réseaux séparés par des virgules"
  local a; for a in ${CFG_APPS//,/ }; do dss_valid_app_id "$a" || usage_die "APPS : identifiant invalide ($a)"; done
  local tu; for tu in ${CFG_TECH_USERS//,/ }; do
    [[ "$tu" =~ ^([a-z_][a-z0-9_-]{0,31}):(admin|tech):(/[^:]+)$ ]] || usage_die "TECH_USERS : <compte>:<admin|tech>:</chemin/clé.pub> ($tu)"
  done
}

dss_load_server_config() { # [file]
  local f=${1:-$(dss_path "$DSS_ETC/server.conf")}
  if [ -n "${1:-}" ] || [ -f "$f" ]; then dss_parse_kv "$f" CFG_ "$DSS_SERVER_KEYS"; DSS_CONFIG_FILE=$f; else DSS_CONFIG_FILE=defaults; fi
  dss_server_defaults
  dss_server_validate
  dss_proxy_export
}

# ---- Optional outbound proxy ---------------------------------------------------------------------------------------
# Direct connection by default. With HTTPS_PROXY: Server Setup's own downloads (curl, apt), APT for the automatic
# updates, the rootless Docker daemon of each account (image pulls) and tailscaled use it; the loopback and the LAN
# never do.
dss_proxy_no() { printf 'localhost,127.0.0.1,::1%s%s' "${CFG_LAN_SUBNETS:+,$CFG_LAN_SUBNETS}" "${CFG_NO_PROXY:+,$CFG_NO_PROXY}"; }
dss_proxy_export() {
  [ -n "$CFG_HTTPS_PROXY" ] || return 0
  export http_proxy=$CFG_HTTPS_PROXY https_proxy=$CFG_HTTPS_PROXY HTTP_PROXY=$CFG_HTTPS_PROXY HTTPS_PROXY=$CFG_HTTPS_PROXY
  export no_proxy NO_PROXY; no_proxy=$(dss_proxy_no); NO_PROXY=$no_proxy
}
# dss_proxy_file <path> <mode> <owner|->: content on stdin, written when a proxy is configured; without one, a file
# written earlier by Server Setup is removed. 0 = unchanged, 10 = written or removed (the service must reload it).
dss_proxy_file() {
  local real before; real=$(dss_path "$1"); before=$(cat "$real" 2>/dev/null || true)
  if [ -n "$CFG_HTTPS_PROXY" ]; then write_file "$1" "$2" "$3" || return $?
  else
    cat >/dev/null
    [ -f "$real" ] && grep -qF "$DSS_MARK" "$real" && act "retirer la configuration de proxy $1 (HTTPS_PROXY vide)" rm -f "$real"
  fi
  [ "$DSS_DRY_RUN" = 1 ] || [ "$(cat "$real" 2>/dev/null || true)" = "$before" ] || return 10
  return 0
}

# ---- Application definition ------------------------------------------------------------------------------
dss_valid_app_id() { [[ "$1" =~ ^[a-z][a-z0-9-]{1,30}$ ]]; }
dss_valid_user() {
  [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || return 1
  case "$1" in root | admin | ubuntu | docker | sudo | adm | lxd | daemon | bin | sys | nobody) return 1 ;; esac
}

dss_app_defaults() { # after parsing APP_*
  # A key given EMPTY (EXPOSE=, TAILSCALE_SERVICE=) means « none » and is kept: ${VAR-default} below, not ${VAR:-…}.
  : "${APP_APP_KIND:=generic}" "${APP_APP_DESCRIPTION:=}"
  : "${APP_SSH_PUBKEY_FILE:=}" "${APP_SSH_FROM:=}" "${APP_TASKS_MAX:=4096}"
  : "${APP_PORT_BASE:=auto}" "${APP_SUBNET_PREFIX:=auto}" "${APP_BIND_ADDRESSES:=}"
  : "${APP_DOCKER_POOL:=auto}" "${APP_BACKUP_EXEMPT:=}"
  # Defaults of an environment already registered are its registry values (app_prepare): flagged here.
  DSS_APP_DEFAULTED=" "; [ -n "${APP_APP_USER:-}" ] || DSS_APP_DEFAULTED+="APP_USER "; [ -n "${APP_TAILSCALE_SERVICE+x}" ] || DSS_APP_DEFAULTED+="TAILSCALE_SERVICE "
  if [ "$APP_APP_KIND" = dentalos-local ]; then
    # DentalOS Local standards: account dentalos_local (STD-01), Tailscale service svc:dentalos (STD-07) when
    # Tailscale is managed.
    : "${APP_APP_USER:=dentalos_local}"
    if [ "${CFG_TAILSCALE:-install}" = install ]; then : "${APP_TAILSCALE_SERVICE=svc:dentalos}"; else : "${APP_TAILSCALE_SERVICE:=}"; fi
    : "${APP_MEMORY_MAX:=6G}" "${APP_CPU_QUOTA:=250%}" "${APP_EXPOSE=54/tcp:lan,64/tcp:lan}" "${APP_BACKEND_PORT:=53}"
    : "${APP_BACKUP_DAILY_GB:=0.2}" "${APP_DISK_BUDGET_GB:=80}"
  else
    : "${APP_APP_USER:=$(printf '%s' "$APP_APP_ID" | tr '-' '_')}" "${APP_TAILSCALE_SERVICE:=}"
    : "${APP_MEMORY_MAX:=2G}" "${APP_CPU_QUOTA:=100%}" "${APP_EXPOSE:=}" "${APP_BACKEND_PORT:=}"
    : "${APP_BACKUP_DAILY_GB:=0.1}" "${APP_DISK_BUDGET_GB:=20}"
  fi
}

dss_app_validate() {
  dss_valid_app_id "$APP_APP_ID" || usage_die "APP_ID invalide (a-z, 0-9, -, 2 à 31 caractères, commence par une lettre)"
  case "$APP_APP_KIND" in dentalos-local | sanad | generic | witness) ;; *) usage_die "APP_KIND : dentalos-local, sanad, generic ou witness" ;; esac
  dss_valid_user "$APP_APP_USER" || usage_die "APP_USER invalide ou réservé : $APP_APP_USER"
  [ "$APP_APP_USER" != "${CFG_ADMIN_USER:-dentalos-admin}" ] || usage_die "APP_USER ne peut pas être le compte administrateur"
  [ -z "$APP_SSH_PUBKEY_FILE" ] || [[ "$APP_SSH_PUBKEY_FILE" == /* ]] || usage_die "SSH_PUBKEY_FILE : chemin absolu"
  local s; for s in ${APP_SSH_FROM//,/ }; do valid_cidr "$s" || usage_die "SSH_FROM (application) : adresse ou CIDR IPv4 ($s)"; done
  [[ "$APP_MEMORY_MAX" =~ ^[0-9]+[MGT]$ ]] || usage_die "MEMORY_MAX : ex. 6G"
  [[ "$APP_CPU_QUOTA" =~ ^[0-9]{1,4}%$ ]] || usage_die "CPU_QUOTA : ex. 250%"
  [[ "$APP_TASKS_MAX" =~ ^[0-9]{2,6}$ ]] || usage_die "TASKS_MAX : nombre"
  [ "$APP_PORT_BASE" = auto ] || { [[ "$APP_PORT_BASE" =~ ^[0-9]{4,5}$ ]] && [ $((APP_PORT_BASE % 100)) -eq 0 ] && [ "$APP_PORT_BASE" -ge 1100 ] && [ "$APP_PORT_BASE" -le 65400 ]; } \
    || usage_die "PORT_BASE : auto ou multiple de 100 (1100-65400)"
  [ "$APP_SUBNET_PREFIX" = auto ] || [[ "$APP_SUBNET_PREFIX" =~ ^10\.[0-9]{1,3}\.[0-9]{1,3}$ ]] || usage_die "SUBNET_PREFIX : auto ou 10.x.y"
  [ "$APP_DOCKER_POOL" = auto ] || [ "$APP_DOCKER_POOL" = keep ] || [[ "$APP_DOCKER_POOL" =~ ^10\.[0-9]{1,3}\.0\.0/16$ ]] || usage_die "DOCKER_POOL : auto, keep ou 10.x.0.0/16"
  local e; for e in ${APP_EXPOSE//,/ }; do
    case "$e" in lan | tailscale) continue ;; esac
    [[ "$e" =~ ^[0-9]{1,2}/(tcp|udp)(:(lan|tailscale))?$ ]] || usage_die "EXPOSE : <décalage 0-99>/<tcp|udp>:<lan|tailscale>[,…] ($e)"
  done
  local ip; for ip in ${APP_BIND_ADDRESSES//,/ }; do
    { valid_cidr "$ip" && [[ "$ip" != */* ]]; } || usage_die "BIND_ADDRESSES : adresses IPv4 ($ip)"
    [ "$ip" != 0.0.0.0 ] || usage_die "BIND_ADDRESSES : 0.0.0.0 refusé (adresse exacte)"
  done
  [ -z "$APP_TAILSCALE_SERVICE" ] || [[ "$APP_TAILSCALE_SERVICE" =~ ^svc:[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] || usage_die "TAILSCALE_SERVICE : svc:<nom>"
  case "$APP_BACKUP_EXEMPT" in '' | lab) ;; *) usage_die "BACKUP_EXEMPT : vide ou lab (laboratoire sans disque de sauvegarde, journalisé)" ;; esac
  if [ "$APP_APP_KIND" = dentalos-local ]; then
    # STD-06: the Installer takes the first address outside 100.64.0.0/10 as the LAN address; the firewall opens the
    # first one. They must agree: the first address is the LAN address, never a Tailscale address.
    local first=${APP_BIND_ADDRESSES%%,*}
    [ -z "$first" ] || ! cidr_overlap "$first/32" 100.64.0.0/10 || usage_die "BIND_ADDRESSES : la première adresse doit être l'adresse LAN réservée, pas une adresse Tailscale ($first)"
  else
    [ -z "$APP_BACKUP_EXEMPT" ] || usage_die "BACKUP_EXEMPT : réservé à APP_KIND=dentalos-local"
  fi
  [ -z "$APP_BACKEND_PORT" ] || [[ "$APP_BACKEND_PORT" =~ ^[0-9]{1,2}$ ]] || usage_die "BACKEND_PORT : décalage 0-99 dans le bloc de ports"
  [[ "$APP_BACKUP_DAILY_GB" =~ ^[0-9]+(\.[0-9]+)?$ ]] || usage_die "BACKUP_DAILY_GB : nombre (Go par jour)"
  [[ "$APP_DISK_BUDGET_GB" =~ ^[0-9]{1,5}$ ]] || usage_die "DISK_BUDGET_GB : nombre (Go)"
}

# dss_load_app_def <file | ''> [overrides as KEY=value…]: APP_* variables.
dss_load_app_def() {
  local f=$1; shift
  unset "${!APP_@}" 2>/dev/null || true
  [ -z "$f" ] || dss_parse_kv "$f" APP_ "$DSS_APP_KEYS"
  local kv; for kv in "$@"; do
    dss_known_key "${kv%%=*}" "$DSS_APP_KEYS" || usage_die "option d'application inconnue : ${kv%%=*}"
    dss_safe_value "${kv#*=}" || usage_die "valeur de ${kv%%=*} avec des caractères interdits"
    printf -v "APP_${kv%%=*}" '%s' "${kv#*=}"
  done
  [ -n "${APP_APP_ID:-}" ] || usage_die "APP_ID manquant"
  dss_app_defaults
  dss_app_validate
}
