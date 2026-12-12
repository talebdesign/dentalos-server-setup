# Step 10 — time. SOURCED.
# Time zone (TIMEZONE, default Africa/Casablanca), NTP through systemd-timesyncd (or an existing chrony/ntp,
# kept), hardware clock in UTC. Without Internet the RTC keeps the time and timesyncd stores the last
# synchronised time (/var/lib/systemd/timesync/clock): the clock never goes back to 1970 at boot.
# On a shared server the time zone is changed only if it is still the installation default (Etc/UTC or UTC).

# shellcheck shell=bash
step_10_title() { echo "Synchronisation de l'heure"; }

step_10_apply() {
  local tz; tz=$(timedatectl show -p Timezone --value 2>/dev/null)
  [ -f "$(dss_path "/usr/share/zoneinfo/$CFG_TIMEZONE")" ] || die "fuseau horaire inconnu : $CFG_TIMEZONE"
  if [ "$tz" = "$CFG_TIMEZONE" ]; then say "fuseau horaire : $tz (déjà en place)"
  elif dss_server_shared && [ "$tz" != Etc/UTC ] && [ "$tz" != UTC ] && [ -n "$tz" ]; then
    warn "serveur partagé au fuseau $tz : non modifié (les journaux des autres applications en dépendent) ; changer à la main si décidé"
  else act "fuseau horaire $CFG_TIMEZONE" timedatectl set-timezone "$CFG_TIMEZONE"; fi
  if dss_pkg_installed chrony || dss_pkg_installed ntp || dss_pkg_installed ntpsec; then
    say "service de temps existant (chrony/ntp) : conservé"
  else
    if [ -n "$CFG_NTP_SERVERS" ]; then
      write_file /etc/systemd/timesyncd.conf.d/50-dentalos-server-setup.conf 644 - <<EOF
$DSS_MARK (step 10).
[Time]
NTP=${CFG_NTP_SERVERS//,/ }
FallbackNTP=ntp.ubuntu.com 0.ubuntu.pool.ntp.org 1.ubuntu.pool.ntp.org
EOF
      [ "$DSS_DRY_RUN" = 1 ] || systemctl try-restart systemd-timesyncd.service
    fi
    systemctl is-enabled --quiet systemd-timesyncd 2>/dev/null || act "activer systemd-timesyncd" systemctl enable --now systemd-timesyncd.service
  fi
  [ "$(timedatectl show -p NTP --value 2>/dev/null)" = yes ] || act "activer la synchronisation NTP" timedatectl set-ntp true
  [ "$(timedatectl show -p LocalRTC --value 2>/dev/null)" = no ] || act "horloge matérielle en UTC" timedatectl set-local-rtc 0
  # Write the (synchronised) system time to the RTC, so that a boot without network starts at the right time.
  if [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = yes ] && [ -e "$(dss_path /dev/rtc0)" ] && have hwclock; then
    act "recopier l'heure synchronisée dans l'horloge matérielle" hwclock --systohc --utc
  fi
}

step_10_check() {
  local tz ntp sync rtc
  tz=$(timedatectl show -p Timezone --value 2>/dev/null)
  [ "$tz" = "$CFG_TIMEZONE" ] && chk 10 timezone reco OK "$tz" || chk 10 timezone reco WARN "fuseau ${tz:-?} (configuré : $CFG_TIMEZONE)"
  ntp=$(timedatectl show -p NTP --value 2>/dev/null); sync=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
  [ "$ntp" = yes ] && chk 10 ntp-enabled block OK "synchronisation NTP activée" || chk 10 ntp-enabled block FAIL "NTP désactivé"
  if [ "$sync" = yes ]; then chk 10 ntp-synchronized reco OK "horloge synchronisée ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
  else chk 10 ntp-synchronized reco WARN "horloge non synchronisée (Internet ou NTP injoignable ; l'horloge matérielle assure l'heure hors ligne)"; fi
  rtc=$(timedatectl show -p LocalRTC --value 2>/dev/null)
  [ "$rtc" = no ] && chk 10 rtc-utc reco OK "horloge matérielle en UTC" || chk 10 rtc-utc reco WARN "horloge matérielle à l'heure locale"
  if [ -e "$(dss_path /dev/rtc0)" ] && have hwclock; then
    local hw sys d; hw=$(hwclock --get --utc 2>/dev/null | head -n 1); sys=$(date +%s)
    if [ -n "$hw" ]; then d=$(( $(date -d "$hw" +%s 2>/dev/null || echo "$sys") - sys )); d=${d#-}
      [ "$d" -le 5 ] && chk 10 rtc-drift reco OK "écart horloge matérielle / système : ${d} s" || chk 10 rtc-drift reco WARN "écart horloge matérielle / système : ${d} s (pile CMOS ?)"
    fi
  else chk 10 rtc-drift info SKIP "horloge matérielle non accessible (machine virtuelle ?)"; fi
  [ -f "$(dss_path /var/lib/systemd/timesync/clock)" ] && chk 10 offline-clock info OK "dernière heure synchronisée mémorisée (démarrage hors ligne)" || true
}
