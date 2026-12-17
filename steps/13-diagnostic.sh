# Step 13 — DentalOS Server Check (final diagnostic). SOURCED. READ-ONLY.
# Re-runs the checks of steps 01-12, the conflict checks of the registry, and produces:
#   - a report for the technician (text), - a JSON report (schema dentalos-server-check/1, docs/rapport-json.md)
#     for DentalOS Dashboard, both in /var/log/dentalos-server/reports/ (600) with « latest » links.
# Verdict: READY | READY WITH WARNINGS | NOT READY — never READY when a blocking check fails.
# No secret is ever read: no .env, no key material (fingerprints only), no password, no auth key.

# shellcheck shell=bash
step_13_title() { echo "Diagnostic final"; }
step_13_apply() { :; }

dss_run_all_checks() {
  local n
  for n in 01 02 03 04 05 06 07 08 09 10 11 12; do
    [ "${DSS_CHK_QUIET:-0}" = 1 ] || printf '\n%s[%s/13] %s%s\n' "$C_B" "$n" "$("step_${n}_title")" "$C_0"
    "step_${n}_check" || true
  done
  [ "${DSS_CHK_QUIET:-0}" = 1 ] || printf '\n%s[13/13] %s%s\n' "$C_B" "Conflits entre applications" "$C_0"
  dss_conflicts
}

dss_report_json() {
  local verdict=$1 host os kern cpu cores mem avail rootfree reboot first id
  host=$(hostname 2>/dev/null); os="$(dss_os_field PRETTY_NAME)"; kern=$(uname -r); cpu=$(grep -m1 '^model name' "$(dss_path /proc/cpuinfo)" 2>/dev/null | cut -d: -f2 | sed 's/^ *//')
  cores=$(nproc 2>/dev/null || echo 0); mem=$(( $(dss_meminfo_kib MemTotal || echo 0) / 1024 )); avail=$(( $(dss_meminfo_kib MemAvailable || echo 0) / 1024 ))
  rootfree=$(df -BG -P / 2>/dev/null | awk 'NR == 2 { sub(/G/, "", $4); print $4 }')
  reboot=0; [ -f "$(dss_path /var/run/reboot-required)" ] && reboot=1
  local ok=0 warn=0 failb=0 failr=0 l st lvl
  for l in "${DSS_CHK[@]}"; do IFS='|' read -r _ _ lvl st _ <<< "$l"
    case "$st" in OK) ok=$((ok + 1)) ;; WARN) warn=$((warn + 1)) ;; FAIL) [ "$lvl" = block ] && failb=$((failb + 1)) || failr=$((failr + 1)) ;; esac; done
  printf '{"schema":"dentalos-server-check/1","tool":{"name":"DentalOS Server Setup","version":%s},' "$(json_s "$DSS_VERSION")"
  printf '"generated_at":%s,"verdict":%s,' "$(json_s "$(dss_now)")" "$(json_s "$verdict")"
  printf '"counts":{"ok":%s,"warn":%s,"fail_blocking":%s,"fail_recommended":%s},' "$ok" "$warn" "$failb" "$failr"
  printf '"server":{"hostname":%s,"os":%s,"kernel":%s,"arch":%s,"cpu":%s,"cores":%s,"ram_mib":%s},' \
    "$(json_s "$host")" "$(json_s "$os")" "$(json_s "$kern")" "$(json_s "$(uname -m)")" "$(json_s "$cpu")" "$(json_n "$cores")" "$(json_n "$mem")"
  printf '"resources":{"ram_available_mib":%s,"root_free_gib":%s,"load1":%s},' "$(json_n "$avail")" "$(json_n "$rootfree")" "$(json_n "$(cut -d' ' -f1 /proc/loadavg 2>/dev/null)")"
  printf '"reboot_required":%s,' "$(json_b "$reboot")"
  printf '"versions":%s,' "$(cat "$(dss_path "$DSS_VAR/state/versions.json")" 2>/dev/null || echo '{}')"
  printf '"applications":['; first=1
  for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
    [ $first = 1 ] || printf ','; first=0
    printf '{"id":%s,"kind":%s,"user":%s,"uid":%s,"gid":%s,"subuid_start":%s,"subgid_start":%s,"sub_count":%s,"docker_socket":%s,' \
      "$(json_s "$R_APP_ID")" "$(json_s "$R_APP_KIND")" "$(json_s "$R_APP_USER")" "$(json_n "$R_UID")" "$(json_n "$R_GID")" "$(json_n "$R_SUBUID_START")" "$(json_n "$R_SUBGID_START")" "$(json_n "$R_SUBUID_COUNT")" "$(json_s "$R_DOCKER_SOCK")"
    printf '"home":%s,"port_base":%s,"port_end":%s,"subnet_prefix":%s,"docker_pool":%s,"expose":%s,"bind_addresses":%s,' \
      "$(json_s "$R_HOME")" "$(json_n "$R_PORT_BASE")" "$(json_n "$R_PORT_END")" "$(json_s "$R_SUBNET_PREFIX")" "$(json_s "$R_DOCKER_POOL")" "$(json_s "$R_EXPOSE")" "$(json_s "$R_BIND_ADDRESSES")"
    printf '"tailscale_service":%s,"backend_port":%s,"memory_max":%s,"cpu_quota":%s,"tasks_max":%s,"backup_dir":%s,"services":%s,"status":%s,' \
      "$(json_s "$R_TAILSCALE_SERVICE")" "$(json_n "$([ -n "$R_BACKEND_PORT" ] && echo $((R_PORT_BASE + R_BACKEND_PORT)))")" "$(json_s "$R_MEMORY_MAX")" "$(json_s "$R_CPU_QUOTA")" "$(json_n "$R_TASKS_MAX")" "$(json_s "$R_BACKUP_DIR")" "$(json_s "$R_SERVICES")" "$(json_s "$R_STATUS")"
    printf '"docker_networks":['
    local nf=1 n sub
    while read -r n; do [ -n "$n" ] || continue
      sub=$(dss_as_user "$R_APP_USER" docker network inspect --format '{{range .IPAM.Config}}{{.Subnet}} {{end}}' "$n" 2>/dev/null | xargs)
      [ $nf = 1 ] || printf ','; nf=0; printf '{"name":%s,"subnets":%s}' "$(json_s "$n")" "$(json_s "$sub")"
    done < <(timeout 20 bash -c '. "$1/lib/common.sh"; dss_as_user "$2" docker network ls --format "{{.Name}}"' _ "$DSS_HOME" "$R_APP_USER" 2>/dev/null)
    printf ']}'
  done
  printf '],"unmanaged_environments":['; first=1
  local u uid lg sr so pr rs
  while read -r u uid lg sr so pr rs; do [ -n "$u" ] || continue
    [ $first = 1 ] || printf ','; first=0
    printf '{"user":%s,"uid":%s,"linger":%s,"subuid":%s,"rootless_socket":%s,"dentalos_profile":%s,"reasons":%s}' "$(json_s "$u")" "$(json_n "$uid")" "$(json_b "$lg")" "$(json_s "$sr")" "$(json_b "$so")" "$(json_s "$pr")" "$(json_s "$rs")"
  done < <(dss_unmanaged_envs)
  printf '],"listeners":['; first=1
  local proto addr port puid proc
  while read -r proto addr port puid proc; do [ -n "$port" ] || continue
    [ $first = 1 ] || printf ','; first=0
    printf '{"proto":%s,"address":%s,"port":%s,"uid":%s,"process":%s}' "$(json_s "$proto")" "$(json_s "$addr")" "$(json_n "$port")" "$(json_n "$puid")" "$(json_s "$proc")"
  done < <(dss_listeners | sort -u)
  printf '],"checks":%s}\n' "$(dss_checks_json)"
}

# dss_server_check [--json] [--quiet]: prints the table (+ JSON on stdout with --json), writes both reports,
# returns 0 READY, 10 READY WITH WARNINGS, 3 NOT READY.
dss_server_check() {
  local json=0 a; for a in "$@"; do case "$a" in --json) json=1; DSS_CHK_QUIET=1 ;; --quiet) DSS_CHK_QUIET=1 ;; esac; done
  DSS_CHK=()
  [ "$json" = 1 ] || printf '%sDentalOS Server Check %s — %s — %s%s\n' "$C_B" "$DSS_VERSION" "$(hostname)" "$(dss_now)" "$C_0"
  dss_run_all_checks
  local verdict; verdict=$(dss_verdict)
  local d stamp txt js; d=$(dss_path "$DSS_LOGDIR/reports"); stamp=$(dss_stamp)
  if [ "$(dss_uid)" -eq 0 ] && (umask 077; mkdir -p "$d") 2>/dev/null; then
    js="$d/check-$stamp.json"; txt="$d/check-$stamp.txt"
    (umask 077; dss_report_json "$verdict" > "$js")
    (umask 077; { printf 'DentalOS Server Check %s — %s — %s\nVERDICT : %s\n\n' "$DSS_VERSION" "$(hostname)" "$(dss_now)" "$verdict"
      local l s id lvl st msg; for l in "${DSS_CHK[@]}"; do IFS='|' read -r s id lvl st msg <<< "$l"; printf '%s %-4s %-6s %-30s %s\n' "$s" "$st" "$lvl" "$id" "$msg"; done
      echo; dss_inventory_text; } > "$txt")
    ln -sfn "$(basename "$js")" "$d/latest.json"; ln -sfn "$(basename "$txt")" "$d/latest.txt"
  fi
  if [ "$json" = 1 ]; then if [ -n "${js:-}" ]; then cat "$js"; else dss_report_json "$verdict"; fi
  else
    local c=$C_OK; case "$verdict" in "NOT READY") c=$C_FAIL ;; "READY WITH WARNINGS") c=$C_WARN ;; esac
    printf '\n%sVERDICT : %s%s\n' "$c$C_B" "$verdict" "$C_0"
    [ -z "${js:-}" ] || printf 'Rapports : %s (technicien), %s (JSON)\n' "$DSS_LOGDIR/reports/$(basename "$txt")" "$DSS_LOGDIR/reports/$(basename "$js")"
    [ -f "$(dss_path /var/run/reboot-required)" ] && printf 'Redémarrage nécessaire (non effectué) : à planifier avec le propriétaire.\n'
  fi
  case "$verdict" in READY) return "$EX_OK" ;; "READY WITH WARNINGS") return "$EX_WARN" ;; *) return "$EX_NOT_READY" ;; esac
}

dss_inventory_text() {
  echo "APPLICATIONS GÉRÉES"
  printf '  %-16s %-16s %-6s %-12s %-12s %-11s %-12s %s\n' ID COMPTE UID SUBUID PORTS SOUS-RÉSEAU POOL TAILSCALE
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
    printf '  %-16s %-16s %-6s %-12s %-12s %-11s %-12s %s\n' "$R_APP_ID" "$R_APP_USER" "$R_UID" "$R_SUBUID_START" "$R_PORT_BASE-$R_PORT_END" "$R_SUBNET_PREFIX" "$R_DOCKER_POOL" "${R_TAILSCALE_SERVICE:--}"
  done
  echo; echo "ENVIRONNEMENTS NON GÉRÉS (détectés, jamais modifiés)"
  local out; out=$(dss_unmanaged_envs)
  if [ -n "$out" ]; then printf '  %-16s %-6s %-7s %-16s %-8s %-22s %s\n' COMPTE UID LINGER SUBUID SOCKET PROFIL MOTIFS; printf '%s\n' "$out" | awk '{ printf "  %-16s %-6s %-7s %-16s %-8s %-22s %s\n", $1, $2, $3, $4, $5, $6, $7 }'
  else echo "  aucun"; fi
}
