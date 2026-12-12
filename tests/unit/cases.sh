# Unit test cases (sourced by tests/run.sh). Each t_* runs in its own subshell with a fresh fake root.
# shellcheck shell=bash disable=SC2317

conf_example() { cp "$ROOT/examples/server.conf.example" "$T/server.conf"; sed -i 's#^ADMIN_PUBKEY_FILE=.*#ADMIN_PUBKEY_FILE=#' "$T/server.conf"; chmod 644 "$T/server.conf"; }

# ---- configuration ---------------------------------------------------------------------------------------------
t_config_example_valid() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  assert '[ "$CFG_TIMEZONE" = Africa/Casablanca ] && [ "$CFG_ADMIN_USER" = dentalos-admin ] && [ "$CFG_APPS" = cabinet-exemple ]'; }
t_config_defaults_without_file() { load_libs; dss_load_server_config ""
  assert '[ "$DSS_CONFIG_FILE" = defaults ] && [ "$CFG_RETENTION_DAYS" = 90 ] && [ "$CFG_PORT_POOL" = 61000-64900 ]'; }
t_config_unknown_key_refused() { load_libs; conf_example; echo 'ROOT_PASSWORD=x' >> "$T/server.conf"
  ( dss_load_server_config "$T/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; }
t_config_injection_refused() { load_libs; conf_example; echo 'SERVER_NAME=$(touch /tmp/pwned)' >> "$T/server.conf"
  ( dss_load_server_config "$T/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; assert '[ ! -e /tmp/pwned ]'; }
t_config_version_refused() { load_libs; conf_example; sed -i 's/^DSS_CONFIG_VERSION=1/DSS_CONFIG_VERSION=2/' "$T/server.conf"
  ( dss_load_server_config "$T/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; }
t_config_world_writable_refused() { load_libs; conf_example; chmod 666 "$T/server.conf"
  [ "$(stat -c %a "$T/server.conf")" = 666 ] || return 0   # file modes not enforced on this file system
  ( dss_load_server_config "$T/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; }
t_config_authkey_value_refused() { load_libs; conf_example; echo 'TAILSCALE_AUTHKEY_FILE=tskey-auth-abc' >> "$T/server.conf"
  ( dss_load_server_config "$T/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 2 ]' "(une clé à la place d'un chemin)"; }
t_app_def_examples_valid() { load_libs; dss_load_server_config ""; local f
  for f in "$ROOT"/examples/apps.d/*.conf; do ( dss_load_app_def "$f" ) >/dev/null || { echo "invalide : $f"; return 1; }; done; }
t_app_def_bind_any_refused() { load_libs; dss_load_server_config ""
  ( dss_load_app_def "" APP_ID=x1 BIND_ADDRESSES=0.0.0.0 ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; }
t_app_def_reserved_user_refused() { load_libs; dss_load_server_config ""
  ( dss_load_app_def "" APP_ID=x1 APP_USER=root ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'
  ( dss_load_app_def "" APP_ID=x1 APP_USER=dentalos-admin ) >/dev/null 2>&1; assert '[ $? -eq 2 ]'; }
t_app_def_dentalos_defaults() { load_libs; dss_load_server_config ""; dss_load_app_def "" APP_ID=cab APP_KIND=dentalos-local
  assert '[ "$APP_APP_USER" = cab ] && [ "$APP_MEMORY_MAX" = 6G ] && [ "$APP_EXPOSE" = "54/tcp:lan,64/tcp:lan" ] && [ "$APP_BACKEND_PORT" = 53 ]'; }

# ---- allocations ------------------------------------------------------------------------------------------------
t_subuid_next_after_all_ranges() { load_libs
  printf 'autreapp:100000:65536\nsanad:231072:65536\n' > "$R/etc/subuid"; printf 'autreapp:100000:65536\nsanad:300000:65536\n' > "$R/etc/subgid"
  assert '[ "$(dss_next_sub_start)" = 393216 ]' "(après 365536, aligné sur 65536)"; }
t_subuid_first_range() { load_libs; assert '[ "$(dss_next_sub_start)" = 131072 ]' "(≥ 100000, aligné)"; }
t_port_alloc_skips_registry_profiles_and_listeners() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry"
  printf 'APP_ID=a\nAPP_USER=a\nPORT_BASE=61000\nPORT_END=61099\n' > "$R/etc/dentalos-server/registry/a.env"
  add_user olddev 1002; mkdir -p "$R/home/olddev/.config/dentalos"; printf 'DLI_INSTANCE=old\nDLI_PORT_BASE=61100\n' > "$R/home/olddev/.config/dentalos/instance.env"
  printf 'tcp LISTEN 0 4096 127.0.0.1:61221 0.0.0.0:* users:(("rootlesskit",pid=1,fd=3))\n' > "$T/out/ss"
  assert '[ "$(dss_alloc_port_base)" = 61300 ]' "(61000 registre, 61100 profil DentalOS, 61200 port en écoute)"; }
t_port_block_explicit_conflict() { load_libs; dss_load_server_config ""
  printf 'tcp LISTEN 0 4096 192.168.50.10:57443 0.0.0.0:*\n' > "$T/out/ss"
  assert '! dss_port_block_free 57400' && assert 'dss_port_block_free 57500'; }
t_subnet_alloc_skips_taken_and_routes() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry"; printf 'APP_ID=a\nAPP_USER=a\nSUBNET_PREFIX=10.249.64\n' > "$R/etc/dentalos-server/registry/a.env"
  printf '10.249.65.0/24 dev eth9 proto kernel scope link\n' > "$T/out/ip"
  assert '[ "$(dss_alloc_subnet_prefix)" = 10.249.66 ]'; }
t_docker_pool_avoids_lan() { load_libs; CFG_LAN_SUBNETS=10.200.0.0/16; dss_server_defaults
  assert '[ "$(dss_alloc_docker_pool)" = 10.201.0.0/16 ]'; }
t_cidr_helpers() { load_libs
  assert 'cidr_overlap 10.0.0.0/8 10.249.57.0/24' && assert '! cidr_overlap 192.168.0.0/24 192.168.1.0/24' && assert 'valid_cidr 192.168.0.0/24' && assert '! valid_cidr 300.1.1.1'; }

# ---- conflicts / verdict ----------------------------------------------------------------------------------------
t_conflicts_detect_subuid_overlap() { load_libs; dss_load_server_config ""
  printf 'a:100000:65536\nb:150000:65536\n' > "$R/etc/subuid"; printf 'a:100000:65536\n' > "$R/etc/subgid"
  DSS_CHK_QUIET=1; DSS_CHK=(); dss_conflicts
  assert '[ "$(dss_verdict)" = "NOT READY" ]' && assert 'printf "%s\n" "${DSS_CHK[@]}" | grep -q "subuid-overlap|block|FAIL"'; }
t_conflicts_detect_foreign_port_in_block() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry"; printf 'APP_ID=a\nAPP_USER=a\nUID=1001\nPORT_BASE=61000\nPORT_END=61099\n' > "$R/etc/dentalos-server/registry/a.env"
  printf 'tcp LISTEN 0 4096 127.0.0.1:61053 0.0.0.0:* users:(("nginx",pid=999999,fd=3))\n' > "$T/out/ss"
  DSS_CHK_QUIET=1; DSS_CHK=(); dss_conflicts
  # uid of pid 999999 is unknown here (no such process): no false accusation; with a known foreign uid it fails.
  assert 'printf "%s\n" "${DSS_CHK[@]}" | grep -q "port-owners|block|OK"'; }
t_verdict_levels() { load_libs; DSS_CHK_QUIET=1
  DSS_CHK=(); chk 01 a block OK x; chk 01 b reco OK y; assert '[ "$(dss_verdict)" = READY ]'
  chk 01 c reco FAIL z; assert '[ "$(dss_verdict)" = "READY WITH WARNINGS" ]'
  chk 01 d block FAIL w; assert '[ "$(dss_verdict)" = "NOT READY" ]'; }

# ---- JSON ----------------------------------------------------------------------------------------------------------
t_json_escaping_valid() { load_libs; DSS_CHK_QUIET=1; DSS_CHK=()
  chk 01 quote reco WARN 'a "b" \c'"$(printf '\t')"'d é'; chk 02 x block OK "ligne"
  local out; out=$(dss_checks_json); printf '%s' "$out" | json_valid || { echo "$out"; return 1; }
  assert 'printf "%s" "$out" | grep -q "\\\\\"b\\\\\""'; }
t_report_json_valid_with_apps() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry" "$R/proc"; printf 'MemTotal: 16000000 kB\nMemAvailable: 9000000 kB\n' > "$R/proc/meminfo"
  printf 'APP_ID=cab\nAPP_KIND=dentalos-local\nAPP_USER=cab\nUID=1001\nGID=1001\nPORT_BASE=61000\nPORT_END=61099\nSUBNET_PREFIX=10.249.64\nDOCKER_POOL=10.200.0.0/16\nEXPOSE=54/tcp:lan\nBACKEND_PORT=53\n' > "$R/etc/dentalos-server/registry/cab.env"
  add_user cab 1001; add_user sanad 1003; printf 'sanad:231072:65536\n' > "$R/etc/subuid"
  DSS_CHK_QUIET=1; DSS_CHK=(); chk 01 x block OK "ok"
  local out; out=$(dss_report_json READY); printf '%s' "$out" | json_valid || { echo "$out" | head -c 2000; return 1; }
  assert 'printf "%s" "$out" | grep -q "\"schema\":\"dentalos-server-check/1\""'
  assert 'printf "%s" "$out" | grep -q "\"user\":\"sanad\""' "(environnement non géré détecté)"; }

# ---- changes: dry-run, foreign files ----------------------------------------------------------------------------
t_dry_run_writes_nothing() { load_libs; DSS_DRY_RUN=1
  printf 'contenu\n' | write_file /etc/demo.conf 644 - >/dev/null; act "x" touch "$R/should-not-exist" >/dev/null
  assert '[ ! -e "$R/etc/demo.conf" ] && [ ! -e "$R/should-not-exist" ]'; }
t_write_file_never_overwrites_foreign() { load_libs
  printf 'PasswordAuthentication yes\n' > "$R/etc/foreign.conf"
  printf 'autre\n' | write_file /etc/foreign.conf 644 - >/dev/null 2>&1
  assert '[ "$(cat "$R/etc/foreign.conf")" = "PasswordAuthentication yes" ]'; }
t_write_file_rewrites_own_with_backup() { load_libs; DSS_RUN_STAMP=T1
  printf '%s v1\n' "$DSS_MARK" | write_file /etc/own.conf 644 - >/dev/null
  printf '%s v2\n' "$DSS_MARK" | write_file /etc/own.conf 644 - >/dev/null
  assert 'grep -q v2 "$R/etc/own.conf"' && assert 'grep -q v1 "$R/var/lib/dentalos-server/backups/T1/etc/own.conf"'; }

# ---- SSH ---------------------------------------------------------------------------------------------------------
t_ssh_dropin_content() { load_libs; dss_load_server_config ""
  local c; c=$(dss_ssh_dropin_content)
  assert 'printf "%s\n" "$c" | grep -qx "PasswordAuthentication no"' && assert 'printf "%s\n" "$c" | grep -qx "PermitRootLogin no"'
  assert '! printf "%s\n" "$c" | grep -q "^AllowUsers"' "(AllowUsers exclurait les autres applications)"
  CFG_SSH_DISABLE_PASSWORD=0; c=$(dss_ssh_dropin_content); assert '! printf "%s\n" "$c" | grep -q "^PasswordAuthentication"'; }
t_pubkey_private_refused() { load_libs
  printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----\n' > "$T/k"
  ( dss_check_pubkey "$T/k" ) >/dev/null 2>&1; assert '[ $? -ne 0 ]'; }
t_ssh_apply_refuses_without_admin_key() { load_libs; dss_load_server_config ""
  printf 'install ok installed' > "$T/out/dpkg-query"
  add_user dentalos-admin 1000
  ( step_08_apply ) >/dev/null 2>&1; assert '[ $? -ne 0 ]' && assert '[ ! -e "$R/etc/ssh/sshd_config.d/00-dentalos-server-setup.conf" ]'; }

# ---- firewall ------------------------------------------------------------------------------------------------------
t_firewall_rules_from_registry() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  mkdir -p "$R/etc/dentalos-server/registry"
  printf 'APP_ID=cab\nAPP_USER=cab\nPORT_BASE=61000\nPORT_END=61099\nEXPOSE=54/tcp:lan,64/tcp:lan\nBIND_ADDRESSES=192.168.50.10\n' > "$R/etc/dentalos-server/registry/cab.env"
  local r; r=$(dss_fw_rules)
  assert 'printf "%s\n" "$r" | grep -qx "limit in from 192.168.50.0/24 to any port 22 proto tcp comment '"'"'dss: SSH LAN'"'"'"'
  assert 'printf "%s\n" "$r" | grep -q "allow in from 192.168.50.0/24 to 192.168.50.10 port 61054 proto tcp comment '"'"'dss:cab LAN'"'"'"'
  assert 'printf "%s\n" "$r" | grep -q "port 61064"' && assert '! printf "%s\n" "$r" | grep -q "61032"' "(PostgreSQL jamais ouvert)"; }
t_firewall_active_never_reset() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  printf 'Status: active\nDefault: deny (incoming), allow (outgoing)\n' > "$T/out/ufw"; echo 1 > "$T/out/rc.systemctl"   # no firewalld
  step_09_apply >/dev/null 2>&1
  assert 'grep -q "^ufw limit in from 192.168.50.0/24" "$DSS_TEST_LOG"' "(chemin UFW réellement exercé)"
  assert '! grep -Eq "^ufw (--force )?reset|^ufw default|^ufw --force enable" "$DSS_TEST_LOG"' "(pare-feu actif : ni reset, ni défauts, ni réactivation)"; }
t_firewall_shared_not_enabled() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  printf 'Status: inactive\n' > "$T/out/ufw"; add_user sanad 1003; printf 'sanad:231072:65536\n' > "$R/etc/subuid"
  step_09_apply >/dev/null 2>&1
  assert '! grep -q "^ufw --force enable" "$DSS_TEST_LOG"' "(serveur partagé : pas d'activation sans FIREWALL_ENABLE_ON_SHARED=1)"; }

# ---- applications --------------------------------------------------------------------------------------------------
t_app_prepare_refuses_existing_unmanaged_account() { load_libs; dss_load_server_config ""
  add_user sanad 1003
  ( app_prepare "" APP_ID=sanad APP_KIND=sanad APP_USER=sanad ) >/dev/null 2>&1; assert '[ $? -ne 0 ]'
  assert '[ ! -e "$R/etc/dentalos-server/registry/sanad.env" ]' && assert '! grep -q "^useradd\|^usermod" "$DSS_TEST_LOG"'; }
t_app_prepare_dry_run_changes_nothing() { load_libs; dss_load_server_config ""; DSS_DRY_RUN=1
  app_prepare "$ROOT/examples/apps.d/temoin.conf" >/dev/null 2>&1
  assert '[ ! -d "$R/etc/dentalos-server/registry" ] || [ -z "$(ls "$R/etc/dentalos-server/registry")" ]'
  assert '! grep -Eq "^(useradd|usermod|loginctl enable|ufw|systemctl (enable|start|daemon-reload))" "$DSS_TEST_LOG"'; }
t_app_prepare_two_apps_distinct() { load_libs; dss_load_server_config ""
  printf 'install ok installed' > "$T/out/dpkg-query"   # Docker prerequisites present (steps 03-04 done)
  # Apply with stubs: useradd is a stub, so emulate the account creation it would do.
  cat > "$STUBS/useradd" <<'EOF'
#!/bin/bash
printf 'useradd %s\n' "$*" >> "$DSS_TEST_LOG"; u=${@: -1}; n=$(( $(awk -F: 'END { print NR }' "$DSS_SYSROOT/etc/passwd") + 1000 ))
printf '%s:x:%s:%s::/home/%s:/bin/bash\n' "$u" "$n" "$n" "$u" >> "$DSS_SYSROOT/etc/passwd"; mkdir -p "$DSS_SYSROOT/home/$u"
EOF
  cat > "$STUBS/usermod" <<'EOF'
#!/bin/bash
printf 'usermod %s\n' "$*" >> "$DSS_TEST_LOG"
case "$1" in --add-subuids) printf '%s:%s:%s\n' "$3" "${2%-*}" 65536 >> "$DSS_SYSROOT/etc/subuid" ;; --add-subgids) printf '%s:%s:%s\n' "$3" "${2%-*}" 65536 >> "$DSS_SYSROOT/etc/subgid" ;; esac
EOF
  chmod +x "$STUBS/useradd" "$STUBS/usermod"
  app_engine_setup() { :; }; app_compose_selftest() { :; }; app_systemd_setup() { :; }; app_firewall_apply() { :; }
  ( app_prepare "$ROOT/examples/apps.d/temoin.conf" ) > "$T/p1.log" 2>&1 || { cat "$T/p1.log"; return 1; }
  ( app_prepare "" APP_ID=cabinet-b APP_KIND=dentalos-local APP_USER=cabinet_b ) > "$T/p2.log" 2>&1 || { cat "$T/p2.log"; return 1; }
  dss_reg_load temoin; local p1=$R_PORT_BASE s1=$R_SUBNET_PREFIX u1=$R_SUBUID_START d1=$R_DOCKER_POOL
  dss_reg_load cabinet-b; local p2=$R_PORT_BASE s2=$R_SUBNET_PREFIX u2=$R_SUBUID_START d2=$R_DOCKER_POOL
  assert '[ "$p1" != "$p2" ] && [ "$s1" != "$s2" ] && [ "$u1" != "$u2" ] && [ "$d1" != "$d2" ]' "($p1/$p2 $s1/$s2 $u1/$u2 $d1/$d2)"
  # Re-run: no duplication, same reservations.
  ( app_prepare "$ROOT/examples/apps.d/temoin.conf" ) > "$T/rerun.log" 2>&1 || { cat "$T/rerun.log"; return 1; }; dss_reg_load temoin
  assert '[ "$R_PORT_BASE" = "$p1" ] && [ "$(grep -c "^temoin_app:" "$R/etc/subuid")" = 1 ] && [ "$(grep -c "^useradd" "$DSS_TEST_LOG")" = 2 ]'
  DSS_CHK_QUIET=1; DSS_CHK=(); dss_conflicts; assert '[ "$(dss_verdict)" = READY ]'
  assert 'grep -q "^DSS_PORT_BASE=$p2" "$R/home/cabinet_b/.config/dentalos-server/handoff.env"'; }
t_app_busy_lock_refused() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry" "$R/home/cab/dentalos/.install/update/.lock"; add_user cab 1001
  printf 'APP_ID=cab\nAPP_KIND=dentalos-local\nAPP_USER=cab\nUID=1001\nHOME=/home/cab\nPORT_BASE=61000\nPORT_END=61099\n' > "$R/etc/dentalos-server/registry/cab.env"
  ( app_prepare "" APP_ID=cab APP_KIND=dentalos-local APP_USER=cab ) >/dev/null 2>&1; assert '[ $? -ne 0 ]' "(mise à jour DentalOS en cours)"; }
t_uninstall_plan_keeps_backups_and_executes_nothing() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry"
  printf 'APP_ID=cab\nAPP_USER=cab\nUID=1001\nPORT_BASE=61000\nPORT_END=61099\nSUBUID_START=131072\nSUBUID_COUNT=65536\nSUBGID_START=131072\nSUBGID_COUNT=65536\nBACKUP_DIR=/mnt/dentalos-backup/cab\n' > "$R/etc/dentalos-server/registry/cab.env"
  local p; p=$(app_uninstall_plan cab)
  assert '[ ! -s "$DSS_TEST_LOG" ] || ! grep -Eq "^(userdel|loginctl|ufw|systemctl)" "$DSS_TEST_LOG"' "(rien exécuté)"
  assert '! printf "%s\n" "$p" | grep -q "rm -rf /mnt"' && assert 'printf "%s\n" "$p" | grep -q "CONSERVÉES"'; }

# ---- access sheet ----------------------------------------------------------------------------------------------------
t_access_sheet_no_secret() { load_libs; dss_load_server_config ""; CFG_TAILNET_NAME=exemple.ts.net
  mkdir -p "$R/etc/dentalos-server/registry"
  printf 'APP_ID=cab\nAPP_USER=cab\nPORT_BASE=61000\nPORT_END=61099\nEXPOSE=54/tcp:lan\nBIND_ADDRESSES=192.168.50.10\nTAILSCALE_SERVICE=svc:dentalos\nBACKEND_PORT=53\n' > "$R/etc/dentalos-server/registry/cab.env"
  dss_reg_load cab; local s; s=$(access_sheet_md)
  assert 'printf "%s" "$s" | grep -q "https://dentalos.exemple.ts.net"' && assert 'printf "%s" "$s" | grep -q "https://192.168.50.10:61054"'
  assert '! printf "%s" "$s" | grep -Eqi "tskey|password:|PRIVATE KEY|mot de passe :"'
  access_sheet cab >/dev/null; assert 'ls "$R/var/log/dentalos-server/reports/"acces-cab-*.html >/dev/null'; }

# ---- static safety rules over the whole code base ------------------------------------------------------------------
t_static_forbidden_commands() {
  local hits; hits=$(grep -RnE 'ufw (--force )?reset|serve reset|system prune|volume prune|image prune|network prune|(^|[;&|] *)reboot( |$)|shutdown -r|do-release-upgrade|dist-upgrade|AllowUsers ' \
    "$ROOT/bin" "$ROOT/lib" "$ROOT/steps" "$ROOT/share" | grep -vE '#.*(never|jamais|NEVER|Never|without)|jamais|NEVER|never|retour arrière' )
  [ -z "$hits" ] || { echo "$hits"; return 1; }; }
t_static_no_secret_in_argv() {
  local hits; hits=$(grep -RnE 'auth-?key=[^f$]|--auth-key="?\$\{?k\b|chpasswd <<<|echo .*\$p1' "$ROOT/bin" "$ROOT/lib" "$ROOT/steps" || true)
  [ -z "$hits" ] || { echo "$hits"; return 1; }; }
t_static_docker_always_explicit_socket() {
  # Every docker command run as root goes through dss_as_user (explicit DOCKER_HOST) or is a client-only query.
  local hits; hits=$(grep -RnE '(^|[;&|(] *)docker [a-z]' "$ROOT/lib" "$ROOT/steps" | grep -vE 'dss_as_user|docker compose version|docker buildx version|DOCKER_HOST=|^\s*#|: *#' || true)
  [ -z "$hits" ] || { echo "$hits"; return 1; }; }
t_cli_help_and_usage_codes() {
  bash "$ROOT/bin/dentalos-server-setup" --help >/dev/null; assert '[ $? -eq 0 ]'
  bash "$ROOT/bin/dentalos-server-setup" nimportequoi >/dev/null 2>&1; assert '[ $? -eq 2 ]'
  bash "$ROOT/bin/dentalos-server-setup" version --json | json_valid; }
t_cli_check_json_valid() {
  printf 'MemTotal: 8000000 kB\nMemAvailable: 4000000 kB\n' > "$R/proc/meminfo"
  local out; out=$(bash "$ROOT/bin/dentalos-server-setup" check --json 2>/dev/null); local rc=$?
  printf '%s' "$out" | json_valid || { printf '%s' "$out" | head -c 1500; return 1; }
  assert '[ $rc -eq 3 ] || [ $rc -eq 10 ] || [ $rc -eq 0 ]'; }

# ---- regressions of the independent QA (P0/P1) ------------------------------------------------------------------
t_qa_docker_io_never_removed() { load_libs; dss_load_server_config ""
  printf 'install ok installed' > "$T/out/dpkg-query"   # every package « installed », docker.io included
  ( step_04_apply ) >/dev/null 2>&1; assert '[ $? -ne 0 ]' && assert '! grep -q "^apt-get .*install" "$DSS_TEST_LOG"'; }
t_qa_firewall_not_enabled_without_ssh_path() { load_libs; dss_load_server_config ""; CFG_LAN_SUBNETS=""
  printf 'Status: inactive\n' > "$T/out/ufw"; printf 'port 22\n' > "$T/out/sshd"; DSS_ASSUME_YES=1
  echo 1 > "$T/out/rc.systemctl"   # dedicated server (no system Docker running): the SSH-path guard must refuse
  ( step_09_apply ) >/dev/null 2>&1; assert '[ $? -ne 0 ]' && assert '! grep -q "^ufw --force enable" "$DSS_TEST_LOG"'; }
t_qa_firewall_not_enabled_wrong_ssh_port() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  printf 'Status: inactive\n' > "$T/out/ufw"; printf 'port 2222\n' > "$T/out/sshd"; DSS_ASSUME_YES=1
  ( step_09_apply ) >/dev/null 2>&1; assert '! grep -q "^ufw --force enable" "$DSS_TEST_LOG"'; }
t_qa_firewall_session_not_covered() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  printf 'port 22\n' > "$T/out/sshd"; SSH_CLIENT="203.0.113.9 5555 22"
  assert '! dss_fw_ssh_path >/dev/null' && SSH_CLIENT="192.168.50.20 5555 22" && assert 'dss_fw_ssh_path >/dev/null'; }
t_qa_bad_key_stops_step() { load_libs; dss_load_server_config ""; CFG_ADMIN_PUBKEY_FILE="$T/missing.pub"; add_user dentalos-admin 1000
  ( step_06_apply ) >/dev/null 2>&1; assert '[ $? -ne 0 ]' && assert '! grep -q "^usermod -aG sudo\|authorized" "$DSS_TEST_LOG" || true'; }
t_qa_registry_never_holds_placeholder() { load_libs; dss_load_server_config ""
  printf 'install ok installed' > "$T/out/dpkg-query"
  cat > "$STUBS/useradd" <<'EOS'
#!/bin/bash
exit 1
EOS
  chmod +x "$STUBS/useradd"
  ( app_prepare "" APP_ID=interrompu APP_KIND=generic APP_USER=interrompu_app ) >/dev/null 2>&1
  assert '! grep -q "[<>]" "$R/etc/dentalos-server/registry/interrompu.env"' && assert 'dss_reg_load interrompu'; }
t_qa_manual_pool_overlap_refused() { load_libs; dss_load_server_config ""; mkdir -p "$R/etc/dentalos-server/registry"
  printf 'APP_ID=a\nAPP_USER=a\nDOCKER_POOL=10.200.0.0/16\n' > "$R/etc/dentalos-server/registry/a.env"
  assert '! dss_docker_pool_free 10.200.0.0/16' && assert 'dss_docker_pool_free 10.210.0.0/16'; }
t_qa_act_failure_stops() { load_libs
  ( act "commande qui échoue" false; echo continued ) > "$T/o" 2>&1; assert '[ $? -ne 0 ] && ! grep -q continued "$T/o"'; }

t_firewall_stale_rules_only_dss_and_normalised() { load_libs; conf_example; dss_load_server_config "$T/server.conf"
  printf 'Status: active\nDefault: deny (incoming)\n' > "$T/out/ufw"; printf 'port 22\n' > "$T/out/sshd"; echo 1 > "$T/out/rc.systemctl"
  # real `ufw show added` format (lab): « in » dropped; a stale app rule, stale SSH rules (old LAN, any→any short
  # form « limit 22/tcp »), a foreign rule (no dss comment)
  cat > "$T/out/ufw.show" <<'EOS'
Added user rules (see 'ufw status' for running firewall):
ufw limit from 192.168.50.0/24 to any port 22 proto tcp comment 'dss: SSH LAN'
ufw allow in on tailscale0 to any port 22 proto tcp comment 'dss: SSH Tailscale'
ufw allow from 192.168.50.0/24 to any port 41641 proto udp comment 'dss: Tailscale direct LAN'
ufw limit from 10.0.9.0/24 to any port 22 proto tcp comment 'dss: SSH LAN'
ufw limit 22/tcp comment 'dss: SSH'
ufw allow from 192.168.50.0/24 to 192.168.50.10 port 61754 proto tcp comment 'dss:ancienne LAN'
ufw allow 9090/tcp comment 'cockpit'
EOS
  ( step_09_apply ) > "$T/apply.log" 2>&1 || { cat "$T/apply.log"; return 1; }
  assert 'grep -q "^ufw delete allow from 192.168.50.0/24 to 192.168.50.10 port 61754" "$DSS_TEST_LOG"' "(règle d'application obsolète retirée)"
  assert '[ "$(grep -c "^ufw delete" "$DSS_TEST_LOG")" = 1 ]' "(seulement elle : ni SSH, ni règles voulues, ni règle étrangère)"
  assert 'grep -q "règle(s) SSH de Server Setup plus voulues, CONSERVÉES" "$T/apply.log"' "(règles SSH obsolètes signalées, pas retirées)"; }
t_app_prepare_refused_before_any_change_without_prerequisites() { load_libs; dss_load_server_config ""
  ( app_prepare "" APP_ID=tropto APP_KIND=generic APP_USER=tropto_app ) > "$T/o" 2>&1; assert '[ $? -ne 0 ]' && assert 'grep -q "prérequis absents" "$T/o"'
  assert '[ ! -e "$R/etc/dentalos-server/registry/tropto.env" ]' && assert '! grep -q "^useradd" "$DSS_TEST_LOG"'; }
t_session_source_found_under_sudo() { load_libs; SSH_CLIENT=""; unset SSH_CLIENT
  # no SSH_CLIENT in our environment (sudo resets it): the function must not fail and returns an address or nothing
  local s; s=$(dss_session_source); assert '[ -z "$s" ] || valid_cidr "$s"'; }

t_managed_dentalos_profile_not_a_conflict() { load_libs; dss_load_server_config ""
  mkdir -p "$R/etc/dentalos-server/registry" "$R/home/cab/.config/dentalos"; add_user cab 1001
  printf 'APP_ID=cab\nAPP_KIND=dentalos-local\nAPP_USER=cab\nUID=1001\nPORT_BASE=61000\nPORT_END=61099\nSUBNET_PREFIX=10.249.64\n' > "$R/etc/dentalos-server/registry/cab.env"
  printf 'DLI_INSTANCE=cab\nDLI_PORT_BASE=61000\nDLI_SUBNET_PREFIX=10.249.64\n' > "$R/home/cab/.config/dentalos/instance.env"
  DSS_CHK_QUIET=1; DSS_CHK=(); dss_conflicts; assert '[ "$(dss_verdict)" = READY ]' "($(printf '%s;' "${DSS_CHK[@]}"))"
  printf 'DLI_INSTANCE=cab\nDLI_PORT_BASE=61200\nDLI_SUBNET_PREFIX=10.249.64\n' > "$R/home/cab/.config/dentalos/instance.env"
  DSS_CHK=(); dss_conflicts; assert 'printf "%s\n" "${DSS_CHK[@]}" | grep -q "dentalos-profiles|reco|FAIL"'; }

# ---- regressions of the Autoinstall VM test (2026-12-11) --------------------------------------------------------
ram_status() { DSS_CHK_QUIET=1; DSS_CHK=(); step_01_check >/dev/null 2>&1; printf '%s\n' "${DSS_CHK[@]}" | grep '^01|ram|' | cut -d'|' -f3,4; }
t_vm_ram_4gb_machine_not_blocking() { load_libs; dss_load_server_config ""; mkdir -p "$R/proc"
  printf 'MemTotal: 3971072 kB\nMemAvailable: 3000000 kB\n' > "$R/proc/meminfo"   # « 4 GB » VM: 3878 MiB visible
  assert '[ "$(ram_status)" = "reco|WARN" ]' "($(ram_status))"
  printf 'MemTotal: 3355443 kB\n' > "$R/proc/meminfo"                              # 3.2 GiB: below a 4 GB machine
  assert '[ "$(ram_status)" = "block|FAIL" ]'; }
t_vm_sshd_runtime_dir_created() { load_libs
  [ ! -d "$R/run/sshd" ] && dss_sshd -t >/dev/null 2>&1; assert '[ -d "$R/run/sshd" ]' && assert 'grep -q "^sshd -t" "$DSS_TEST_LOG"'; }

# ---- autonomous manual path (rc.4) -----------------------------------------------------------------------------------
t_incompatible_ubuntu_not_ready_without_change() {
  printf 'ID=ubuntu\nVERSION_ID="22.04"\nVERSION_CODENAME=jammy\n' > "$R/etc/os-release"
  printf 'MemTotal: 16000000 kB\n' > "$R/proc/meminfo"
  bash "$ROOT/bin/dentalos-server-setup" --no-color --yes init > "$T/o" 2>&1; local rc=$?
  assert '[ $rc -eq 3 ]' "(rc=$rc)" && assert 'grep -q "aucune modification faite" "$T/o"'
  assert '! grep -Eq "^(apt-get|useradd|usermod|ufw (allow|limit|default|enable|--force)|systemctl (enable|start|disable))" "$DSS_TEST_LOG"'; }
t_offline_diagnostic_not_blocking() { load_libs; dss_load_server_config ""
  echo 2 > "$T/out/rc.getent"; DSS_CHK_QUIET=1; DSS_CHK=(); dss_network_check
  assert 'printf "%s\n" "${DSS_CHK[@]}" | grep -q "net-default-route|reco|FAIL"' && assert '! printf "%s\n" "${DSS_CHK[@]}" | grep -q "|block|FAIL"'; }
load_menu() { load_libs; . "$ROOT/lib/menu.sh"; load_config() { dss_load_server_config ""; }; }
t_configure_wizard_writes_valid_config() { load_menu; add_user tech 1000; mkdir -p "$R/home/tech"
  ssh-keygen -q -t ed25519 -N '' -C 'labo (fictif)' -f "$T/k" >/dev/null
  # answers: admin, pasted key, tz, LAN, IP, UFW yes, Tailscale no, disk none, retention
  printf '%s\n' tech "$(cat "$T/k.pub")" Africa/Casablanca 192.168.50.0/24 192.168.50.10 o n "" 90 o | SUDO_USER=tech dss_configure > "$T/o" 2>&1
  assert '[ -f "$R/etc/dentalos-server/server.conf" ]' "($(tail -5 "$T/o"))"
  ( dss_load_server_config "$R/etc/dentalos-server/server.conf" ) >/dev/null 2>&1; assert '[ $? -eq 0 ]'
  assert 'grep -q "^ADMIN_USER=tech$" "$R/etc/dentalos-server/server.conf" && grep -q "^SSH_DISABLE_PASSWORD=1$" "$R/etc/dentalos-server/server.conf"'
  assert '[ -f "$R/etc/dentalos-server/keys/tech.pub" ]'; }
t_configure_wizard_refuses_private_key_and_keeps_passwords() { load_menu; add_user tech 1000
  printf '%s\n' tech "-----BEGIN OPENSSH PRIVATE KEY-----" | SUDO_USER=tech dss_configure > "$T/o" 2>&1
  assert '[ ! -f "$R/etc/dentalos-server/server.conf" ]' && assert 'grep -qi "privée" "$T/o"'
  printf '%s\n' tech "" UTC 10.0.0.0/24 10.0.0.5 o n "" 30 o | SUDO_USER=tech dss_configure > "$T/o2" 2>&1
  assert 'grep -q "^SSH_DISABLE_PASSWORD=0$" "$R/etc/dentalos-server/server.conf"' "(sans clé : mots de passe SSH conservés)"; }

for t in $(declare -F | awk '{ print $3 }' | grep '^t_'); do run_test "${t#t_}" "$t"; done
