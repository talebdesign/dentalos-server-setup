# DentalOS Server Setup — local registry of application environments. SOURCED.
#
# /etc/dentalos-server/registry/<app-id>.env (644, root, NO secret): what was reserved for an application
# (account, UID/GID, subordinate ranges, Docker socket, port block, subnets, folders, limits, backups, services,
# network access points). Parsed, never executed. Every allocation happens under the global lock (dss_lock),
# so two preparations can never reserve the same resource.
#
# Environments NOT created by Server Setup (an existing Sanad, another application, an older DentalOS Local instance…) are
# DETECTED read-only (accounts, subuid ranges, linger, rootless socket, DentalOS profile, listening ports) and
# taken into account by every allocation and conflict check. They are never modified.

# shellcheck shell=bash
DSS_REG_KEYS="REG_VERSION APP_ID APP_KIND APP_USER APP_DESCRIPTION UID GID HOME SUBUID_START SUBUID_COUNT SUBGID_START
SUBGID_COUNT DOCKER_SOCK PORT_BASE PORT_END SUBNET_PREFIX DOCKER_POOL EXPOSE BIND_ADDRESSES TAILSCALE_SERVICE
BACKEND_PORT MEMORY_MAX CPU_QUOTA TASKS_MAX BACKUP_DIR BACKUP_DAILY_GB DISK_BUDGET_GB SERVICES STATUS CREATED UPDATED"
DSS_SUB_SIZE=65536

dss_reg_dir() { dss_path "$DSS_ETC/registry"; }
dss_reg_file() { printf '%s/%s.env' "$(dss_reg_dir)" "$1"; }
dss_reg_ids() { local f; for f in "$(dss_reg_dir)"/*.env; do [ -f "$f" ] && basename "$f" .env; done; return 0; }
dss_reg_exists() { [ -f "$(dss_reg_file "$1")" ]; }

dss_reg_blank() { local k; unset "${!R_@}" 2>/dev/null || true; for k in $DSS_REG_KEYS; do printf -v "R_$k" '%s' ""; done; }

# dss_reg_load <id>: R_* variables (every key defined, empty when absent).
dss_reg_load() {
  dss_reg_blank
  local f; f=$(dss_reg_file "$1")
  [ -f "$f" ] || return 1
  local line key val
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in '' | '#'*) continue ;; esac
    key=${line%%=*}; val=${line#*=}
    dss_known_key "$key" "$DSS_REG_KEYS" || die "registre $1 : clé inconnue $key"
    dss_safe_value "$val" || die "registre $1 : valeur de $key invalide"
    printf -v "R_$key" '%s' "$val"
  done < "$f"
}

# dss_reg_write <id>: from R_* variables (written by Server Setup only).
dss_reg_write() {
  local k v out="$DSS_MARK — registry entry, no secret. Do not edit by hand: dentalos-server-setup app …"
  R_REG_VERSION=1; R_UPDATED=$(dss_now); : "${R_CREATED:=$R_UPDATED}"
  for k in $DSS_REG_KEYS; do v="R_$k"; out+=$'\n'"$k=${!v:-}"; done
  dss_mkdir "$DSS_ETC" 755 -
  dss_mkdir "$DSS_ETC/registry" 755 -
  printf '%s\n' "$out" | write_file "$DSS_ETC/registry/$1.env" 644 -
}

# ---- Facts read from the system (read-only) ----------------------------------------------------------------
# Every subordinate range of the server: "<user> <start> <count>" (subuid and subgid).
dss_sub_ranges() { local kind=$1; awk -F: 'NF >= 3 && $2 ~ /^[0-9]+$/ { print $1, $2, $3 }' "$(dss_path "/etc/sub$kind")" 2>/dev/null; }

# Next free subordinate start: after EVERY range of both files, aligned on 65536, never below 100000.
dss_next_sub_start() {
  local m
  m=$(cat "$(dss_path /etc/subuid)" "$(dss_path /etc/subgid)" 2>/dev/null | awk -F: 'BEGIN { m = 100000 } NF >= 3 && $2 ~ /^[0-9]+$/ { e = $2 + $3; if (e > m) m = e } END { print m }')
  echo $(( (m + DSS_SUB_SIZE - 1) / DSS_SUB_SIZE * DSS_SUB_SIZE ))
}

# Human accounts / application accounts of the server (uid 1000-59999).
dss_human_users() { getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }'; }

# DentalOS instance profile of an account (read-only), if any: prints "PORT_BASE SUBNET_PREFIX INSTANCE".
dss_dentalos_profile_of() {
  local h f pb sp inst; h=$(dss_user_home "$1"); [ -n "$h" ] || return 1
  f=$(dss_path "$h/.config/dentalos/instance.env"); [ -f "$f" ] || return 1
  pb=$(sed -n 's/^DLI_PORT_BASE=\([0-9]*\).*/\1/p' "$f" | tail -n 1)
  sp=$(sed -n 's/^DLI_SUBNET_PREFIX=\([0-9.]*\).*/\1/p' "$f" | tail -n 1)
  inst=$(sed -n 's/^DLI_INSTANCE=\([a-z0-9-]*\).*/\1/p' "$f" | tail -n 1)
  printf '%s %s %s\n' "${pb:-57400}" "${sp:-10.249.57}" "${inst:-?}"
}

# Listening TCP/UDP sockets: "<proto> <addr> <port> <uid|-> <process|->".
dss_listeners() {
  ss -Htulnp 2>/dev/null | awk '
    { proto=$1; local=$5; proc="-"; pid="-"
      if (match($0, /users:\(\("[^"]*",pid=[0-9]+/)) { s=substr($0, RSTART, RLENGTH); split(s, a, "\""); proc=a[2]; sub(/.*pid=/, "", s); pid=s }
      n=split(local, p, ":"); port=p[n]; addr=substr(local, 1, length(local) - length(port) - 1)
      gsub(/^\[|\]$/, "", addr); sub(/%.*/, "", addr)
      print proto, addr, port, pid, proc }' | while read -r proto addr port pid proc; do
    local uid=-; [ "$pid" = - ] || uid=$(stat -c %u "/proc/$pid" 2>/dev/null || echo -)
    printf '%s %s %s %s %s\n' "$proto" "$addr" "$port" "$uid" "$proc"
  done
}

# Port blocks already taken: "<base> <end> <owner>" (registry, DentalOS profiles of other accounts).
# Accounts of the registry: their own DentalOS profile is not « another occupant » (checked for coherence instead).
dss_managed_users() (
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && echo "$R_APP_USER"; done
)
dss_taken_blocks() (
  local id u managed; managed=" $(dss_managed_users | tr '\n' ' ') "
  for id in $(dss_reg_ids); do dss_reg_load "$id" && [ -n "$R_PORT_BASE" ] && printf '%s %s registre:%s\n' "$R_PORT_BASE" "${R_PORT_END:-$((R_PORT_BASE + 99))}" "$id"; done
  for u in $(dss_human_users); do
    case "$managed" in *" $u "*) continue ;; esac
    local prof; prof=$(dss_dentalos_profile_of "$u") || continue
    set -- $prof; printf '%s %s dentalos:%s@%s\n' "$1" "$(($1 + 99))" "$3" "$u"
  done
)

dss_port_block_free() { # <base> -> 0 when nothing reserved or listening in [base, base+99]
  local base=$1 end=$(( $1 + 99 )) b e o p
  while read -r b e o; do [ -n "$b" ] || continue; [ "$b" -le "$end" ] && [ "$base" -le "$e" ] && return 1; done < <(dss_taken_blocks)
  while read -r _ _ p _ _; do [[ "$p" =~ ^[0-9]+$ ]] || continue; [ "$p" -ge "$base" ] && [ "$p" -le "$end" ] && return 1; done < <(dss_listeners)
  return 0
}

# Ephemeral ports (SS-17). The kernel picks the local port of outgoing connections in ip_local_port_range (Ubuntu:
# 32768-60999); a block inside it (the DentalOS standard 57400) can find one of its ports taken by an outgoing
# connection when a service starts. Protection: net.ipv4.ip_local_reserved_ports — a GLOBAL setting, so Server Setup
# never writes it: it reports the unreserved ports and prints the command that adds the blocks to the existing list.
dss_eph_range() { awk '{ print $1, $2 }' "$(dss_path /proc/sys/net/ipv4/ip_local_port_range)" 2>/dev/null; }
dss_eph_reserved() { tr -d ' \n' < "$(dss_path /proc/sys/net/ipv4/ip_local_reserved_ports)" 2>/dev/null; }
# dss_eph_unreserved <base> <end>: prints the part of the block inside the ephemeral range and not reserved (empty = safe).
dss_eph_unreserved() {
  local lo hi; read -r lo hi <<< "$(dss_eph_range)"; [[ "${lo:-}" =~ ^[0-9]+$ ]] && [[ "${hi:-}" =~ ^[0-9]+$ ]] || return 0
  local a=$1 b=$2; [ "$a" -lt "$lo" ] && a=$lo; [ "$b" -gt "$hi" ] && b=$hi; [ "$a" -le "$b" ] || return 0
  printf '%s\n' "$(dss_eph_reserved)" | awk -v a="$a" -v b="$b" -F, '
    { for (i = 1; i <= NF; i++) { n = split($i, r, "-"); s = r[1]; e = (n > 1 ? r[2] : r[1]); if (s ~ /^[0-9]+$/) { rs[++k] = s; re[k] = e } } }
    END { first = ""; for (p = a; p <= b; p++) { ok = 0; for (j = 1; j <= k; j++) if (p >= rs[j] && p <= re[j]) { ok = 1; break }
            if (!ok) { if (first == "") first = p; last = p } }
          if (first != "") printf "%s-%s", first, last }'
}
# Command (printed, never executed) that adds <ranges> to the reserved list, keeping the existing reservations.
dss_eph_command() {
  local cur; cur=$(dss_eph_reserved)
  printf "sudo sh -c \"echo 'net.ipv4.ip_local_reserved_ports = %s' > /etc/sysctl.d/60-dentalos-reserved-ports.conf\" && sudo sysctl --system" "${cur:+$cur,}$1"
}

dss_alloc_port_base() {
  local lo=${CFG_PORT_POOL%-*} hi=${CFG_PORT_POOL#*-} b
  for ((b = lo; b <= hi; b += 100)); do dss_port_block_free "$b" && { echo "$b"; return 0; }; done
  return 1
}

# Subnet prefixes (10.x.y) taken: registry, DentalOS profiles, host routes, LAN subnets.
dss_taken_prefixes() (
  local id u managed; managed=" $(dss_managed_users | tr '\n' ' ') "
  for id in $(dss_reg_ids); do dss_reg_load "$id" && [ -n "$R_SUBNET_PREFIX" ] && echo "$R_SUBNET_PREFIX"; done
  for u in $(dss_human_users); do case "$managed" in *" $u "*) continue ;; esac; local prof; prof=$(dss_dentalos_profile_of "$u") || continue; set -- $prof; echo "$2"; done
)
dss_host_nets() { # CIDRs routed or configured on the host + configured LAN subnets
  ip -4 -o route show 2>/dev/null | awk '$1 ~ /\// { print $1 }'
  ip -4 -o addr show 2>/dev/null | awk '{ print $4 }'
  local c; for c in ${CFG_LAN_SUBNETS//,/ }; do echo "$c"; done
}
dss_prefix_free() { # <10.x.y>
  local p=$1 t n
  while read -r t; do [ "$t" = "$p" ] && return 1; done < <(dss_taken_prefixes)
  while read -r n; do [ -n "$n" ] && valid_cidr "$n" && cidr_overlap "$p.0/24" "$n" && return 1; done < <(dss_host_nets)
  return 0
}
dss_alloc_subnet_prefix() {
  local a=${CFG_SUBNET_POOL%-*} b=${CFG_SUBNET_POOL#*-} x lo hi y
  x=$(echo "$a" | cut -d. -f2); lo=$(echo "$a" | cut -d. -f3); hi=$(echo "$b" | cut -d. -f3)
  for ((y = lo; y <= hi; y++)); do dss_prefix_free "10.$x.$y" && { echo "10.$x.$y"; return 0; }; done
  return 1
}

# Default address pool of an application's rootless daemon (networks Docker creates on its own): one /16 per
# application in 10.200-10.239, never overlapping the LAN, the host routes or another application's pool.
# Pools in use: registry + default-address-pools of other accounts' daemon.json (read-only).
dss_used_pools() (
  local id u h
  for id in $(dss_reg_ids); do dss_reg_load "$id" && [[ "$R_DOCKER_POOL" == */* ]] && echo "$R_DOCKER_POOL"; done
  for u in $(dss_human_users); do h=$(dss_user_home "$u"); [ -n "$h" ] || continue
    grep -oE '"base"[[:space:]]*:[[:space:]]*"[0-9./]+"' "$(dss_path "$h/.config/docker/daemon.json")" 2>/dev/null | grep -oE '[0-9]+(\.[0-9]+){3}/[0-9]+'
  done
)
dss_docker_pool_free() { # <cidr>
  local c=$1 x
  while read -r x; do [ -n "$x" ] && valid_cidr "$x" && cidr_overlap "$c" "$x" && return 1; done < <(dss_used_pools; dss_host_nets)
  return 0
}
dss_alloc_docker_pool() (
  local n
  for ((n = 200; n <= 239; n++)); do dss_docker_pool_free "10.$n.0.0/16" && { echo "10.$n.0.0/16"; return 0; }; done
  return 1
)

# ---- Inventory -----------------------------------------------------------------------------------------------
# Unmanaged environments: accounts outside the registry (and other than the administrator) that carry an application:
# linger, a rootless socket, a DentalOS profile, rootless container data or units (Docker / Podman) next to a
# subordinate range, or a network listener on a non-loopback address. A subordinate range ALONE is not an environment:
# useradd gives one to every new account on Ubuntu 24.04 (`ubuntu` account of cloud images, a technician) — DSS-D03.
# "<user> <uid> <linger> <subuid> <socket> <profile> <reasons>" (reasons: linger,socket,profile,rootless-data,listener)
dss_unmanaged_envs() (
  local u uid managed=" " id lg sr so pr h rs lsn d
  for id in $(dss_reg_ids); do dss_reg_load "$id" && managed+="$R_APP_USER "; done
  managed+="${CFG_ADMIN_USER:-dentalos-admin} "
  lsn=" $(dss_listeners | awk '$2 !~ /^(127\.|::1$|localhost)/ && $4 != "-" { print $4 }' | sort -u | tr '\n' ' ')"
  for u in $(dss_human_users); do
    case "$managed" in *" $u "*) continue ;; esac
    uid=$(id -u "$u" 2>/dev/null) || continue
    rs=""
    lg=no; dss_linger "$u" && { lg=yes; rs+=",linger"; }
    sr=$(awk -F: -v u="$u" '$1 == u { print $2 "+" $3; exit }' "$(dss_path /etc/subuid)" 2>/dev/null); sr=${sr:--}
    so=no; [ -S "$(dss_path "/run/user/$uid/docker.sock")" ] && { so=yes; rs+=",socket"; }
    pr=$(dss_dentalos_profile_of "$u" 2>/dev/null | awk '{ print "dentalos:" $3 "/" $1 }'); pr=${pr:--}; [ "$pr" = - ] || rs+=",profile"
    h=$(dss_user_home "$u")
    if [ "$sr" != - ] && [ -n "$h" ]; then
      for d in .local/share/docker .local/share/containers .config/systemd/user/docker.service .config/containers; do
        [ -e "$(dss_path "$h/$d")" ] && { rs+=",rootless-data"; break; }
      done
    fi
    case "$lsn" in *" $uid "*) rs+=",listener" ;; esac
    [ -z "$rs" ] || printf '%s %s %s %s %s %s %s\n' "$u" "$uid" "$lg" "$sr" "$so" "$pr" "${rs#,}"
  done
)

# Shared server: something else already runs here (unmanaged application accounts, a system container engine:
# Docker — apt or snap —, Podman, LXD). Server Setup is then more conservative (updates, firewall, time zone).
dss_server_shared() {
  [ -n "$(dss_unmanaged_envs)" ] && return 0
  local u; for u in docker.service snap.docker.dockerd.service podman.service podman.socket lxd.service snap.lxd.daemon.service; do
    systemctl is-active --quiet "$u" 2>/dev/null && return 0
  done
  return 1
}

# ---- Conflicts ------------------------------------------------------------------------------------------------
# dss_conflicts: chk lines (step 13 and `app conflicts`). FAIL = real conflict.
dss_conflicts() {
  local kind out
  for kind in uid gid; do
    out=$(dss_sub_ranges "$kind" | sort -k2,2n | awk -v k="sub$kind" '
      { if (NR > 1 && $2 < pe) printf "%s %s chevauche %s ; ", k, $1, pu; if ($2 + $3 > pe) { pe = $2 + $3; pu = $1 } }')
    if [ -z "$out" ]; then chk 13 "sub$kind-overlap" block OK "aucune plage sub$kind ne se chevauche"
    else chk 13 "sub$kind-overlap" block FAIL "$out"; fi
  done
  out=$(dss_taken_blocks | sort -n | awk '{ if (NR > 1 && $1 <= pe) printf "%s chevauche %s ; ", $3, po; if ($2 > pe) { pe = $2; po = $3 } }')
  if [ -z "$out" ]; then chk 13 port-blocks block OK "blocs de ports disjoints"; else chk 13 port-blocks block FAIL "$out"; fi
  out=$(dss_taken_prefixes | sort | uniq -d | tr '\n' ' ')
  if [ -z "$out" ]; then chk 13 subnet-prefixes block OK "préfixes de sous-réseaux distincts"; else chk 13 subnet-prefixes block FAIL "préfixes en double : $out"; fi
  # A port of a registered block listened to by ANOTHER account.
  local id bad=""
  for id in $(dss_reg_ids); do
    dss_reg_load "$id" || continue
    while read -r proto addr port uid proc; do
      [[ "$port" =~ ^[0-9]+$ ]] || continue
      [ "$port" -ge "$R_PORT_BASE" ] && [ "$port" -le "$R_PORT_END" ] || continue
      [ "$uid" = - ] || [ "$uid" = "$R_UID" ] || bad+="$port/$proto ($proc, uid $uid) dans le bloc de $id ; "
    done < <(dss_listeners)
  done
  if [ -z "$bad" ]; then chk 13 port-owners block OK "chaque port d'un bloc réservé est tenu par son application"; else chk 13 port-owners block FAIL "$bad"; fi
  # DentalOS profile of a managed account written with other values than those reserved for it.
  out=$(for id in $(dss_reg_ids); do dss_reg_load "$id" || continue; prof=$(dss_dentalos_profile_of "$R_APP_USER") || continue
    set -- $prof; [ "$1" = "$R_PORT_BASE" ] && [ "$2" = "$R_SUBNET_PREFIX" ] || printf '%s : profil %s/%s ≠ réservé %s/%s ; ' "$id" "$1" "$2" "$R_PORT_BASE" "$R_SUBNET_PREFIX"; done)
  if [ -z "$out" ]; then chk 13 dentalos-profiles reco OK "profils DentalOS des environnements gérés conformes aux réservations"
  else chk 13 dentalos-profiles reco FAIL "${out}corriger par init-profile avec les valeurs de « app handoff »"; fi
  local eph="" u; for id in $(dss_reg_ids); do dss_reg_load "$id" && [ -n "$R_PORT_BASE" ] || continue
    u=$(dss_eph_unreserved "$R_PORT_BASE" "${R_PORT_END:-$((R_PORT_BASE + 99))}"); [ -z "$u" ] || eph+="${eph:+,}$u"; done
  if [ -z "$eph" ]; then chk 13 ephemeral-ports reco OK "blocs réservés hors des ports éphémères, ou réservés (ip_local_reserved_ports)"
  else chk 13 ephemeral-ports reco WARN "ports $eph dans la plage éphémère ($(dss_eph_range | tr ' ' '-')) non réservés : une connexion sortante peut occuper un port au démarrage d'un service. Réservation (réglage global, décision de l'administrateur) : $(dss_eph_command "$eph")"; fi
  out=$(for id in $(dss_reg_ids); do dss_reg_load "$id" && [ -n "$R_TAILSCALE_SERVICE" ] && echo "$R_TAILSCALE_SERVICE"; done | sort | uniq -d | tr '\n' ' ')
  if [ -z "$out" ]; then chk 13 tailscale-services reco OK "services Tailscale distincts"; else chk 13 tailscale-services reco FAIL "service en double : $out"; fi
}
