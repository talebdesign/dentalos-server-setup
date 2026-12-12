# DentalOS Server Setup — common library. SOURCED by bin/dentalos-server-setup and bin/dentalos-server-check.
# Never run alone. Bash 5 (Ubuntu 24.04).
#
# Conventions
#   - Every system path goes through dss_path (DSS_SYSROOT prefix, tests only).
#   - Every change goes through act / write_file / dss_mkdir: printed in simulation (--dry-run), executed
#     and logged otherwise. Read-only commands are called directly.
#   - Nothing here ever prints or logs a secret. Secrets are read with dss_ask_secret into a variable and
#     handed over through a mode-600 file on tmpfs, never through argv.
#
# Tests only: DSS_SYSROOT prefixes the system FILES read and written; commands MUST then be stubs
# (DSS_STUBS first on PATH, checked by dss_test_guard). DSS_FAKE_UID replaces id -u.

# shellcheck shell=bash
DSS_VERSION=$(cat "$DSS_HOME/VERSION" 2>/dev/null || echo unknown)
DSS_ROOT=${DSS_SYSROOT:-}
DSS_DRY_RUN=${DSS_DRY_RUN:-0}
DSS_ASSUME_YES=${DSS_ASSUME_YES:-0}
DSS_NONINTERACTIVE=${DSS_NONINTERACTIVE:-0}
DSS_ETC=/etc/dentalos-server
DSS_VAR=/var/lib/dentalos-server
DSS_LOGDIR=/var/log/dentalos-server
DSS_LOCK=/run/lock/dentalos-server-setup.lock
DSS_MARK="# Managed by DentalOS Server Setup"

# Exit codes (contract: docs/automatisation.md).
EX_OK=0 EX_FAIL=1 EX_USAGE=2 EX_NOT_READY=3 EX_HUMAN=4 EX_LOCKED=5 EX_INTEGRITY=6 EX_WARN=10

dss_path() { printf '%s%s' "$DSS_ROOT" "$1"; }

dss_test_guard() {
  [ -n "$DSS_ROOT" ] || return 0
  [ -n "${DSS_STUBS:-}" ] && [ -d "$DSS_STUBS" ] || { echo "DSS_SYSROOT sans DSS_STUBS : refusé" >&2; exit "$EX_USAGE"; }
  case ":$PATH:" in ":$DSS_STUBS:"*) ;; *) echo "DSS_SYSROOT : DSS_STUBS doit être en tête du PATH" >&2; exit "$EX_USAGE" ;; esac
}

dss_uid() { if [ -n "$DSS_ROOT" ] && [ -n "${DSS_FAKE_UID:-}" ]; then echo "$DSS_FAKE_UID"; else id -u; fi; }
dss_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
dss_stamp() { date -u +%Y%m%dT%H%M%SZ; }

# ---- Output ----------------------------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_OK=$'\e[32m' C_WARN=$'\e[33m' C_FAIL=$'\e[31m' C_DIM=$'\e[2m' C_B=$'\e[1m' C_0=$'\e[0m'
else C_OK='' C_WARN='' C_FAIL='' C_DIM='' C_B='' C_0=''; fi

say()  { printf '%s\n' "$*"; dss_log "INFO $*"; }
warn() { printf '%sATTENTION%s : %s\n' "$C_WARN" "$C_0" "$*" >&2; dss_log "WARN $*"; }
die()  { printf '%sREFUSÉ%s : %s\n' "$C_FAIL" "$C_0" "$*" >&2; dss_log "DIE $*"; exit "${DSS_DIE_CODE:-$EX_FAIL}"; }
usage_die() { DSS_DIE_CODE=$EX_USAGE die "$*"; }
title() { printf '\n%s== %s%s\n' "$C_B" "$*" "$C_0"; dss_log "STEP $*"; }

DSS_LOGFILE=""
dss_log() {
  [ -n "$DSS_LOGFILE" ] || return 0
  printf '%s %s\n' "$(dss_now)" "$*" >> "$DSS_LOGFILE" 2>/dev/null || true
}
dss_log_open() { # opens the setup log (root only, mode 600). Simulation logs too (marked).
  [ "$(dss_uid)" -eq 0 ] || return 0
  local d; d=$(dss_path "$DSS_LOGDIR")
  [ "$DSS_DRY_RUN" = 1 ] && [ ! -d "$d" ] && return 0
  (umask 077; mkdir -p "$d" "$d/reports") 2>/dev/null || return 0
  DSS_LOGFILE="$d/setup.log"
  (umask 077; touch "$DSS_LOGFILE")
  dss_log "---- dentalos-server-setup $DSS_VERSION $([ "$DSS_DRY_RUN" = 1 ] && echo SIMULATION || echo APPLICATION) : $*"
}

# ---- Changes ---------------------------------------------------------------------------------------------
# act <description> <command…> : printed always; executed unless dry-run. A failing command stops the step
# (die): a step is recorded « done » only when every change it made succeeded (resume restarts it otherwise).
act() {
  local what=$1 rc; shift
  if [ "$DSS_DRY_RUN" = 1 ]; then printf '  %s[simulation]%s %s :: %s\n' "$C_DIM" "$C_0" "$what" "$*"; dss_log "SIM $what :: $*"; return 0; fi
  printf '  -> %s\n' "$what"; dss_log "ACT $what :: $*"
  "$@"; rc=$?
  [ "$rc" -eq 0 ] || die "échec (code $rc) : $what"
}

# write_file <path> <mode> <owner|-> : content on stdin. Unchanged file = no-op. A different file that was NOT
# written by Server Setup (no DSS_MARK) is never overwritten: refusal, unless DSS_WRITE_FOREIGN=1 (callers that
# deliberately append, never set by the user).
write_file() {
  local path=$1 mode=$2 owner=$3 content real
  content=$(cat)
  real=$(dss_path "$path")
  if [ -f "$real" ] && [ "$(cat "$real")" = "$content" ]; then printf '  = déjà en place : %s\n' "$path"; return 0; fi
  if [ -f "$real" ] && ! grep -qF "$DSS_MARK" "$real" && [ "${DSS_WRITE_FOREIGN:-0}" != 1 ]; then
    warn "$path existe et n'a pas été écrit par Server Setup : conservé tel quel (examiner à la main)"
    return 3
  fi
  if [ "$DSS_DRY_RUN" = 1 ]; then
    printf '  %s[simulation]%s écrire %s (%s%s)\n' "$C_DIM" "$C_0" "$path" "$mode" "$([ "$owner" = - ] || printf ', %s' "$owner")"
    printf '%s\n' "$content" | sed 's/^/      | /'
    dss_log "SIM write $path"
    return 0
  fi
  [ -f "$real" ] && dss_backup_file "$path"
  mkdir -p "$(dirname "$real")"
  printf '%s\n' "$content" > "$real.dss-new"
  chmod "$mode" "$real.dss-new"
  [ "$owner" = - ] || chown "$owner" "$real.dss-new"
  mv -f "$real.dss-new" "$real"
  printf '  -> écrit : %s\n' "$path"; dss_log "ACT write $path ($mode)"
}

# dss_backup_file <path>: copy kept under /var/lib/dentalos-server/backups/<stamp>/ before any rewrite.
dss_backup_file() {
  [ "$DSS_DRY_RUN" = 1 ] && return 0
  local src dst; src=$(dss_path "$1"); [ -f "$src" ] || return 0
  dst=$(dss_path "$DSS_VAR/backups/${DSS_RUN_STAMP:-$(dss_stamp)}$1")
  mkdir -p "$(dirname "$dst")" && cp -p "$src" "$dst" && chmod go-rwx "$dst"
  dss_log "BACKUP $1 -> $dst"
}

dss_mkdir() { # <path> <mode> <owner|->
  local real; real=$(dss_path "$1")
  if [ -d "$real" ]; then
    [ "$(stat -c %a "$real" 2>/dev/null)" = "$2" ] || act "mode $2 sur $1" chmod "$2" "$real"
    [ "$3" = - ] || [ "$(stat -c %U:%G "$real" 2>/dev/null)" = "$3" ] || act "propriétaire $3 sur $1" chown "$3" "$real"
    return 0
  fi
  act "créer $1 ($2)" install -d -m "$2" $([ "$3" = - ] || printf -- '-o %s -g %s' "${3%%:*}" "${3##*:}") "$real"
}

# ---- Questions -------------------------------------------------------------------------------------------
# dss_confirm <question>: yes with --yes; refused in non-interactive mode without --yes.
dss_confirm() {
  [ "$DSS_ASSUME_YES" = 1 ] && return 0
  [ "$DSS_NONINTERACTIVE" = 1 ] && return 1
  [ -t 0 ] || return 1
  local r; read -r -p "$1 [o/N] " r
  case "$r" in o | O | oui | OUI | y | Y | yes) return 0 ;; *) return 1 ;; esac
}
# dss_confirm_typed <expected> <question>: irreversible operations. --yes is NOT enough.
dss_confirm_typed() {
  [ -t 0 ] || return 1
  local r; printf '%s\nTaper exactement « %s » pour confirmer : ' "$2" "$1"; read -r r
  [ "$r" = "$1" ]
}
# dss_ask_secret <varname> <prompt>: hidden input, never echoed, never logged.
dss_ask_secret() {
  [ -t 0 ] || die "saisie protégée impossible sans terminal ($2)"
  local s; read -r -s -p "$2 : " s; echo
  printf -v "$1" '%s' "$s"
}
# dss_secret_file <content-var>: path of a 600 file on tmpfs holding the value (caller shreds it).
dss_secret_file() {
  local d=/run/dentalos-server; [ -n "$DSS_ROOT" ] && d=$(dss_path /run/dentalos-server)
  (umask 077; mkdir -p "$d")
  local f; f=$(umask 077; mktemp "$d/secret.XXXXXX")
  printf '%s' "${!1}" > "$f"
  printf '%s' "$f"
}
dss_shred() { [ -f "$1" ] && { shred -u "$1" 2>/dev/null || rm -f "$1"; }; return 0; }

# ---- Lock (no two preparations at once) ------------------------------------------------------------------
dss_lock() {
  local f; f=$(dss_path "$DSS_LOCK")
  mkdir -p "$(dirname "$f")" 2>/dev/null || true
  exec 9>>"$f" || die "verrou $DSS_LOCK inaccessible"
  if ! flock -n 9; then
    DSS_DIE_CODE=$EX_LOCKED die "une autre exécution de Server Setup est en cours (verrou $DSS_LOCK : $(cat "$f" 2>/dev/null | head -n 1))"
  fi
  : > "$f"; printf 'pid=%s since=%s cmd=%s\n' "$$" "$(dss_now)" "${DSS_CMD:-?}" >&9
}

# ---- Resume state ----------------------------------------------------------------------------------------
dss_state_file() { dss_path "$DSS_VAR/state/steps.env"; }
dss_state_get() { local f; f=$(dss_state_file); sed -n "s/^$1=\([^ ]*\).*/\1/p" "$f" 2>/dev/null | tail -n 1; }
dss_state_set() { # <key> <value>
  [ "$DSS_DRY_RUN" = 1 ] && return 0
  local f; f=$(dss_state_file); (umask 022; mkdir -p "$(dirname "$f")"); touch "$f"
  grep -v "^$1=" "$f" > "$f.tmp" 2>/dev/null || true
  printf '%s=%s %s\n' "$1" "$2" "$(dss_now)" >> "$f.tmp"; mv -f "$f.tmp" "$f"
}

# ---- Checks: collected, then printed as a table and as JSON ----------------------------------------------
# chk <step 01..13> <id> <level block|reco|info> <status OK|WARN|FAIL|INFO|SKIP> <message>
# A FAIL on a « block » check = NOT READY. A FAIL on a « reco » check counts as a warning.
DSS_CHK=()
chk() {
  local msg=${5//$'\n'/ }; msg=${msg//|//}
  DSS_CHK+=("$1|$2|$3|$4|$msg")
  local c=$C_OK; case "$4" in WARN) c=$C_WARN ;; FAIL) c=$C_FAIL ;; INFO | SKIP) c=$C_DIM ;; esac
  [ "${DSS_CHK_QUIET:-0}" = 1 ] || printf '  %s%-4s%s %-28s %s\n' "$c" "$4" "$C_0" "$2" "$msg"
}
# dss_verdict: READY | READY WITH WARNINGS | NOT READY from DSS_CHK.
dss_verdict() {
  local l block=0 warn=0
  for l in "${DSS_CHK[@]}"; do
    IFS='|' read -r _ _ lvl st _ <<< "$l"
    case "$st" in FAIL) if [ "$lvl" = block ]; then block=$((block + 1)); else warn=$((warn + 1)); fi ;; WARN) warn=$((warn + 1)) ;; esac
  done
  if [ "$block" -gt 0 ]; then echo "NOT READY"; elif [ "$warn" -gt 0 ]; then echo "READY WITH WARNINGS"; else echo READY; fi
}

# ---- JSON (no jq dependency: step 01 runs before any package is installed) -------------------------------
json_s() { # string -> JSON string literal
  local s=$1
  s=${s//\\/\\\\}; s=${s//\"/\\\"}; s=${s//$'\n'/\\n}; s=${s//$'\r'/}; s=${s//$'\t'/\\t}
  s=$(printf '%s' "$s" | tr -d '\000-\010\013\014\016-\037')
  printf '"%s"' "$s"
}
json_n() { [[ "$1" =~ ^-?[0-9]+(\.[0-9]+)?$ ]] && printf '%s' "$1" || printf 'null'; }
json_b() { case "$1" in 1 | true | yes) printf true ;; *) printf false ;; esac; }

dss_checks_json() {
  local first=1 l s id lvl st msg
  printf '['
  for l in "${DSS_CHK[@]}"; do
    IFS='|' read -r s id lvl st msg <<< "$l"
    [ $first = 1 ] || printf ','; first=0
    printf '{"step":%s,"id":%s,"level":%s,"status":%s,"message":%s}' "$(json_s "$s")" "$(json_s "$id")" "$(json_s "$lvl")" "$(json_s "$st")" "$(json_s "$msg")"
  done
  printf ']'
}

# ---- Small helpers ---------------------------------------------------------------------------------------
have() { command -v "$1" >/dev/null 2>&1; }
# dss_safe_value <value>: configuration values are never executed, but they end up in files and messages:
# shell metacharacters, quotes, backslashes and control characters are refused (letters, accents, spaces,
# parentheses and the usual punctuation are accepted).
DSS_UNSAFE_CHARS='[$`"'"'"'\;|&<>]'
dss_safe_value() { [[ ! "$1" =~ $DSS_UNSAFE_CHARS ]] && [[ "$1" != *[[:cntrl:]]* ]]; }
num() { [[ "${1:-}" =~ ^[0-9]+$ ]] && printf '%s' "$1" || printf '0'; }   # integer or 0 (robust arithmetic)
dss_os_field() { sed -n "s/^$1=//p" "$(dss_path /etc/os-release)" 2>/dev/null | tr -d '"' | head -n 1; }
dss_meminfo_kib() { awk -v k="$1:" '$1 == k { print $2 }' "$(dss_path /proc/meminfo)" 2>/dev/null; }
dss_pkg_installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
dss_pkg_version() { dpkg-query -W -f='${Version}' "$1" 2>/dev/null; }
dss_user_exists() { getent passwd "$1" >/dev/null 2>&1; }
dss_user_home() { getent passwd "$1" | cut -d: -f6; }
dss_linger() { [ "$(loginctl show-user "$1" -p Linger --value 2>/dev/null)" = yes ] || [ -e "$(dss_path "/var/lib/systemd/linger/$1")" ]; }

# Run a command as an application account, on ITS rootless daemon only (never an ambiguous docker call).
dss_as_user() { # <user> <command…>
  local u=$1 uid; shift; uid=$(id -u "$u")
  runuser -u "$u" -- env -i HOME="$(dss_user_home "$u")" USER="$u" LOGNAME="$u" PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin \
    XDG_RUNTIME_DIR="/run/user/$uid" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" \
    DOCKER_HOST="unix:///run/user/$uid/docker.sock" "$@"
}

# CIDR helpers (IPv4)
ip_int() { local IFS=.; set -- $1; printf '%s' "$(( ($1 << 24) + ($2 << 16) + ($3 << 8) + $4 ))"; }
cidr_range() { # <a.b.c.d/len> -> "start end"
  local ip=${1%/*} len=${1#*/} s; [ "$len" = "$1" ] && len=32
  s=$(( $(ip_int "$ip") & ((0xFFFFFFFF << (32 - len)) & 0xFFFFFFFF) ))
  printf '%s %s' "$s" $(( s + (1 << (32 - len)) - 1 ))
}
cidr_overlap() { # <cidr1> <cidr2>
  local a1 a2 b1 b2; read -r a1 a2 <<< "$(cidr_range "$1")"; read -r b1 b2 <<< "$(cidr_range "$2")"
  [ "$a1" -le "$b2" ] && [ "$b1" -le "$a2" ]
}
valid_cidr() { [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})(/([0-9]{1,2}))?$ ]] || return 1
  local i; for i in 1 2 3 4; do [ "${BASH_REMATCH[$i]}" -le 255 ] || return 1; done
  [ -z "${BASH_REMATCH[6]}" ] || [ "${BASH_REMATCH[6]}" -le 32 ]; }
