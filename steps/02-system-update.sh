# Step 02 — system updates. SOURCED.
# Never reboots, never changes the Ubuntu release (no do-release-upgrade, no dist-upgrade), never lets
# needrestart restart a service of another application (NEEDRESTART_MODE=l: list only).
# UPDATE_POLICY: auto (= full on a dedicated server, security on a shared one), full (apt-get upgrade: no package
# removed, no new package pulled in), security (unattended-upgrade, security archive only), none.
# Automatic security updates: unattended-upgrades, security origin only, Automatic-Reboot "false".

# shellcheck shell=bash
step_02_title() { echo "Mise à jour du système"; }

dss_apt_env() { env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1 "$@"; }

dss_effective_update_policy() {
  case "$CFG_UPDATE_POLICY" in
    auto) if dss_server_shared; then echo security; else echo full; fi ;;
    *) echo "$CFG_UPDATE_POLICY" ;;
  esac
}

step_02_apply() {
  local os_ver; os_ver=$(dss_os_field VERSION_ID)
  [ "$os_ver" = 24.04 ] || die "Ubuntu $os_ver : aucune mise à jour lancée (24.04 attendu ; aucun changement de version majeure)"
  local pol; pol=$(dss_effective_update_policy)
  say "politique de mise à jour : $pol$([ "$CFG_UPDATE_POLICY" = auto ] && printf ' (automatique : %s)' "$(dss_server_shared && echo 'serveur partagé' || echo 'serveur dédié')")"
  local snap_before; snap_before=$(dss_path "$DSS_VAR/state/packages-before-${DSS_RUN_STAMP}.txt")
  if [ "$DSS_DRY_RUN" != 1 ]; then mkdir -p "$(dirname "$snap_before")"; dpkg-query -W -f='${Package} ${Version}\n' > "$snap_before" 2>/dev/null || true; fi

  local rc=0; dss_proxy_file /etc/apt/apt.conf.d/51dentalos-proxy 644 - <<EOF || rc=$?
$DSS_MARK (step 02): optional outbound proxy (HTTPS_PROXY), APT and the automatic updates
Acquire::http::Proxy "$CFG_HTTPS_PROXY";
Acquire::https::Proxy "$CFG_HTTPS_PROXY";
EOF
  [ "$rc" = 0 ] || [ "$rc" = 10 ] || die "configuration du proxy APT impossible"
  act "actualiser les index APT" dss_apt_env apt-get update -q
  case "$pol" in
    full)
      say "paquets à mettre à jour : $(apt-get -s upgrade 2>/dev/null | grep -c '^Inst ' || echo 0)"
      act "appliquer les mises à jour (upgrade : aucun paquet retiré, aucune version d'Ubuntu changée)" \
        dss_apt_env apt-get -y -q -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold upgrade ;;
    security)
      if have unattended-upgrade; then act "appliquer les correctifs de sécurité seulement (unattended-upgrade)" dss_apt_env unattended-upgrade -v
      else warn "unattended-upgrade absent : correctifs de sécurité appliqués après l'étape 03 (relancer l'étape 02)"; fi ;;
    none) say "aucune mise à jour appliquée (UPDATE_POLICY=none)" ;;
  esac

  if [ "$CFG_SECURITY_UPDATES_AUTO" = 1 ]; then
    dss_pkg_installed unattended-upgrades || act "installer unattended-upgrades" dss_apt_env apt-get install -y -q --no-upgrade unattended-upgrades
    write_file /etc/apt/apt.conf.d/52dentalos-server-setup 644 - <<EOF
// $DSS_MARK (step 02). Security updates only, NEVER an automatic reboot.
// The origins stay those of 50unattended-upgrades (Ubuntu security archive); Docker and Tailscale repositories
// are not in them, so a running application engine is never upgraded behind the technician's back.
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Dependencies "false";
Unattended-Upgrade::Remove-New-Unused-Dependencies "false";
EOF
  fi

  if [ "$DSS_DRY_RUN" != 1 ]; then
    local snap_after diff_f; snap_after=$(dss_path "$DSS_VAR/state/packages-after-${DSS_RUN_STAMP}.txt")
    dpkg-query -W -f='${Package} ${Version}\n' > "$snap_after" 2>/dev/null || true
    diff_f=$(dss_path "$DSS_VAR/state/packages-changes-${DSS_RUN_STAMP}.txt")
    diff "$snap_before" "$snap_after" > "$diff_f" 2>/dev/null || true
    say "changements de paquets : $(grep -c '^>' "$diff_f" 2>/dev/null || echo 0) (détail : $DSS_VAR/state/$(basename "$diff_f"))"
  fi
  dss_reboot_report
}

dss_reboot_report() {
  if [ -f "$(dss_path /var/run/reboot-required)" ]; then
    warn "REDÉMARRAGE NÉCESSAIRE ($(tr '\n' ' ' < "$(dss_path /var/run/reboot-required.pkgs)" 2>/dev/null)) — NON effectué : à planifier hors des heures d'ouverture, avec l'accord du propriétaire"
  fi
}

step_02_check() {
  local os_ver up sec
  os_ver=$(dss_os_field VERSION_ID)
  [ "$os_ver" = 24.04 ] && chk 02 os-release block OK "Ubuntu 24.04" || chk 02 os-release block FAIL "Ubuntu $os_ver"
  up=$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst ' || true)
  sec=$(apt-get -s upgrade 2>/dev/null | grep '^Inst ' | grep -ci 'security' || true)
  if [ "${sec:-0}" -gt 0 ]; then chk 02 security-updates reco WARN "$sec correctif(s) de sécurité en attente ($up mise(s) à jour au total)"
  elif [ "${up:-0}" -gt 0 ]; then chk 02 pending-updates info INFO "$up mise(s) à jour non urgentes en attente"
  else chk 02 pending-updates reco OK "système à jour"; fi
  if [ -f "$(dss_path /var/run/reboot-required)" ]; then chk 02 reboot-required reco WARN "redémarrage nécessaire depuis $(stat -c %y "$(dss_path /var/run/reboot-required)" 2>/dev/null | cut -d. -f1) (non effectué automatiquement)"
  else chk 02 reboot-required reco OK "aucun redémarrage en attente"; fi
  if [ "$CFG_SECURITY_UPDATES_AUTO" = 1 ]; then
    if dss_pkg_installed unattended-upgrades && grep -qs 'Automatic-Reboot "false"' "$(dss_path /etc/apt/apt.conf.d/52dentalos-server-setup)"; then
      chk 02 unattended-upgrades reco OK "correctifs de sécurité automatiques, sans redémarrage automatique"
    else chk 02 unattended-upgrades reco WARN "politique de mises à jour de sécurité automatiques non configurée"; fi
  fi
  if grep -rqsE 'Automatic-Reboot[[:space:]]+"true"' "$(dss_path /etc/apt/apt.conf.d)"; then
    chk 02 auto-reboot block FAIL "un fichier APT active le redémarrage automatique (interruption non autorisée)"
  fi
  local dpkg_broken; dpkg_broken=$(dpkg --audit 2>/dev/null | head -n 1)
  [ -z "$dpkg_broken" ] && chk 02 dpkg-state block OK "base dpkg cohérente" || chk 02 dpkg-state block FAIL "dpkg --audit : $dpkg_broken"
}
