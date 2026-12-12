# Step 07 — systemd. SOURCED.
# Boot order (Boot Resilience, root part):
#   dentalos-wait-addresses@<app>.service (oneshot, system) waits — BOUNDED (WAIT_ADDRESSES_TIMEOUT, default
#   120 s) and logged — until every address the application publishes on (BIND_ADDRESSES) exists; a drop-in on
#   user@<uid>.service orders the account's systemd manager (hence its rootless Docker and its containers) after
#   it. A missing address NEVER blocks the boot: after the timeout the application starts in degraded mode and its
#   own self-check (e.g. the DentalOS Local selfcheck, installed by its installer) repairs. No Internet dependency,
#   no Requires= on tailscaled (ordering only), no second self-check.
# Logs: persistent journal, bounded (JOURNAL_MAX_USE).

# shellcheck shell=bash
step_07_title() { echo "Configuration systemd"; }
DSS_LIBEXEC=/usr/local/lib/dentalos-server-setup

# The Boot Resilience template unit and its script (also installed by app_systemd_setup: `app add` may run before step 07).
dss_install_wait_unit() {
  dss_mkdir "$DSS_LIBEXEC" 755 -
  write_file "$DSS_LIBEXEC/wait-addresses" 755 - < "$DSS_HOME/share/systemd/wait-addresses"
  write_file /etc/systemd/system/dentalos-wait-addresses@.service 644 - < "$DSS_HOME/share/systemd/dentalos-wait-addresses@.service"
  [ "$DSS_DRY_RUN" = 1 ] || systemctl daemon-reload
}

step_07_apply() {
  dss_install_wait_unit
  write_file /etc/systemd/journald.conf.d/50-dentalos-server-setup.conf 644 - <<EOF
$DSS_MARK (step 07): persistent, bounded journal (applications, SSH connections, Server Setup).
[Journal]
Storage=persistent
SystemMaxUse=$CFG_JOURNAL_MAX_USE
EOF
  if [ "$DSS_DRY_RUN" != 1 ]; then systemctl daemon-reload; systemctl try-restart systemd-journald.service 2>/dev/null || true; fi
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_systemd_setup; done
}

app_systemd_setup() { # registry in R_*
  local dropin="/etc/systemd/system/user@$R_UID.service.d/10-dentalos-wait.conf"
  if [ -z "$R_BIND_ADDRESSES" ]; then
    say "$R_APP_ID : publication sur la boucle locale seulement, aucune attente d'adresse nécessaire"
    [ -f "$(dss_path "$dropin")" ] && grep -qF "$DSS_MARK" "$(dss_path "$dropin")" && act "retirer l'attente d'adresses devenue inutile" rm -f "$(dss_path "$dropin")"
  else
    dss_install_wait_unit
    write_file "$dropin" 644 - <<EOF
$DSS_MARK (step 07): the systemd manager of $R_APP_USER (rootless Docker of $R_APP_ID) starts after its
# addresses exist ($R_BIND_ADDRESSES), or after ${CFG_WAIT_ADDRESSES_TIMEOUT} s at most (never blocks the boot).
[Unit]
Wants=dentalos-wait-addresses@$R_APP_ID.service
After=dentalos-wait-addresses@$R_APP_ID.service
EOF
    act "activer dentalos-wait-addresses@$R_APP_ID" systemctl enable "dentalos-wait-addresses@$R_APP_ID.service"
  fi
  [ "$DSS_DRY_RUN" = 1 ] || systemctl daemon-reload
}

app_systemd_check() { # registry in R_*
  systemctl is-active --quiet "user@$R_UID.service" && chk 07 "$R_APP_ID:user-manager" block OK "user@$R_UID.service actif" \
    || chk 07 "$R_APP_ID:user-manager" block FAIL "user@$R_UID.service inactif (linger ?)"
  if [ -n "$R_BIND_ADDRESSES" ]; then
    if systemctl is-enabled --quiet "dentalos-wait-addresses@$R_APP_ID.service" 2>/dev/null && [ -f "$(dss_path "/etc/systemd/system/user@$R_UID.service.d/10-dentalos-wait.conf")" ]; then
      local last; last=$(journalctl -q -u "dentalos-wait-addresses@$R_APP_ID.service" -b -n 1 -o cat 2>/dev/null | cut -c1-100)
      chk 07 "$R_APP_ID:wait-addresses" reco OK "ordre de démarrage garanti (Boot Resilience)${last:+ ; dernier démarrage : $last}"
    else chk 07 "$R_APP_ID:wait-addresses" reco WARN "attente bornée des adresses $R_BIND_ADDRESSES non installée (Boot Resilience)"; fi
  fi
  # Never a hard dependency on Tailscale for an application (LAN must work without it).
  if grep -rqs 'Requires=.*tailscaled' "$(dss_path "/etc/systemd/system/user@$R_UID.service.d")" "$(dss_path "$R_HOME/.config/systemd/user")"; then
    chk 07 "$R_APP_ID:no-tailscale-dep" block FAIL "une unité exige tailscaled (le LAN dépendrait de Tailscale)"
  else chk 07 "$R_APP_ID:no-tailscale-dep" block OK "aucune dépendance de démarrage à Tailscale"; fi
  if [ "$R_APP_KIND" = dentalos-local ]; then
    local t; t=$(dss_as_user "$R_APP_USER" systemctl --user list-timers --all --no-legend 'dentalos-selfcheck-*' 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^dentalos-selfcheck-.*\.timer$/) print $i }' | head -n 1)
    [ -n "$t" ] && chk 07 "$R_APP_ID:selfcheck" info OK "selfcheck DentalOS Local présent : $t (géré par l'installateur DentalOS)" \
      || chk 07 "$R_APP_ID:selfcheck" info INFO "selfcheck DentalOS non encore installé (posé par dentalos-install.sh à l'étape 13)"
  fi
}

step_07_check() {
  [ -x "$(dss_path "$DSS_LIBEXEC/wait-addresses")" ] && [ -f "$(dss_path /etc/systemd/system/dentalos-wait-addresses@.service)" ] \
    && chk 07 wait-addresses-unit reco OK "unité dentalos-wait-addresses@ installée" || chk 07 wait-addresses-unit reco WARN "unité dentalos-wait-addresses@ absente"
  local st; st=$(journalctl --header 2>/dev/null | grep -m1 'File path' | grep -c '/var/log/journal' || true)
  [ "$st" -ge 1 ] && chk 07 journal-persistent reco OK "journal persistant (/var/log/journal)" || chk 07 journal-persistent reco WARN "journal non persistant (perdu au redémarrage)"
  local failed; failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{ print $1 }' | tr '\n' ' ')
  [ -z "$failed" ] && chk 07 failed-units reco OK "aucune unité système en échec" || chk 07 failed-units reco WARN "unités en échec : $failed"
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_systemd_check; done
}
