# Step 03 — dependencies (Ubuntu archive only; Docker and Tailscale come from their official repositories at
# steps 04 and 12, signing keys checked by fingerprint). Already installed packages are NOT upgraded here
# (--no-upgrade): upgrades are step 02's job. No remote script is ever executed.

# shellcheck shell=bash
step_03_title() { echo "Installation des dépendances"; }

# Package -> why (kept short on purpose: every package must have a verified need).
DSS_DEPS=(
  "curl:téléchargements HTTPS (clés des dépôts, contrôles d'accès)"
  "ca-certificates:autorités de certification système"
  "openssl:contrôles TLS, empreintes"
  "gnupg:vérification des clés des dépôts Docker et Tailscale"
  "jq:lecture JSON (rapports, docker info)"
  "iproute2:ip, ss (adresses, ports en écoute)"
  "iputils-ping:diagnostic réseau"
  "bind9-dnsutils:diagnostic DNS (dig)"
  "netcat-openbsd:tests de ports"
  "lsof:fichiers ouverts (diagnostic)"
  "smartmontools:état SMART des disques"
  "nvme-cli:état des SSD NVMe"
  "lm-sensors:températures"
  "pciutils:inventaire matériel"
  "usbutils:inventaire USB (lsusb)"
  "util-linux:lsblk, findmnt, flock, runuser"
  "util-linux-extra:hwclock (horloge matérielle)"
  "e2fsprogs:ext4 (disque de sauvegarde), chattr"
  "parted:partition du disque de sauvegarde (sur confirmation explicite seulement)"
  "rsync:copies de sauvegardes"
  "zstd:compression"
  "xz-utils:compression"
  "acl:permissions fines (setfacl)"
  "uidmap:newuidmap/newgidmap (Docker rootless)"
  "dbus-user-session:session systemd utilisateur (Docker rootless, linger)"
  "slirp4netns:réseau de Docker rootless"
  "systemd-timesyncd:synchronisation NTP"
  "unattended-upgrades:correctifs de sécurité automatiques"
  "ufw:pare-feu"
  "fail2ban:protection contre les tentatives SSH répétées"
  "git:installateur DentalOS (sources)"
  "perl:installateur DentalOS (préflight)"
  "apparmor-utils:profil AppArmor de rootlesskit"
)

dss_deps_wanted() {
  local d p
  for d in "${DSS_DEPS[@]}"; do
    p=${d%%:*}
    case "$p" in fail2ban) [ "$CFG_FAIL2BAN" = 1 ] || continue ;; ufw) [ "$CFG_FIREWALL" = ufw ] || continue ;;
      unattended-upgrades) [ "$CFG_SECURITY_UPDATES_AUTO" = 1 ] || continue ;; esac
    echo "$p"
  done
}

step_03_apply() {
  local missing="" p
  for p in $(dss_deps_wanted); do dss_pkg_installed "$p" || missing+=" $p"; done
  # systemd-timesyncd conflicts with chrony / ntp: never replace an existing time daemon.
  if dss_pkg_installed chrony || dss_pkg_installed ntp || dss_pkg_installed ntpsec; then missing=${missing// systemd-timesyncd/}; fi
  if [ -z "$missing" ]; then say "toutes les dépendances sont déjà installées"
  else
    act "actualiser les index APT" dss_apt_env apt-get update -q
    # shellcheck disable=SC2086
    act "installer :$missing (dépôts Ubuntu, aucune mise à niveau)" dss_apt_env apt-get install -y -q --no-upgrade $missing
  fi
  [ "$DSS_DRY_RUN" = 1 ] || dss_inventory_versions > /dev/null
}

# Inventory of installed versions (text + JSON in the state folder; included in the final report).
dss_inventory_versions() {
  local f j p v first=1
  f=$(dss_path "$DSS_VAR/state/versions.txt"); j=$(dss_path "$DSS_VAR/state/versions.json")
  mkdir -p "$(dirname "$f")"
  : > "$f"; printf '{' > "$j"
  for p in $(dss_deps_wanted) docker-ce docker-ce-rootless-extras docker-compose-plugin docker-buildx-plugin containerd.io tailscale openssh-server systemd linux-image-generic; do
    v=$(dss_pkg_version "$p"); [ -n "$v" ] || v=absent
    printf '%-28s %s\n' "$p" "$v" >> "$f"
    [ $first = 1 ] || printf ',' >> "$j"; first=0
    printf '%s:%s' "$(json_s "$p")" "$(json_s "$v")" >> "$j"
  done
  printf '}' >> "$j"
  echo "$f"
}

step_03_check() {
  local p miss=""
  for p in $(dss_deps_wanted); do
    [ "$p" = systemd-timesyncd ] && { dss_pkg_installed chrony || dss_pkg_installed ntp || dss_pkg_installed ntpsec; } && continue
    dss_pkg_installed "$p" || miss+=" $p"
  done
  [ -z "$miss" ] && chk 03 dependencies block OK "$(dss_deps_wanted | wc -l) dépendances installées" || chk 03 dependencies block FAIL "absentes :$miss"
  local need=""; for p in newuidmap newgidmap; do have "$p" || need+=" $p"; done
  [ -z "$need" ] && chk 03 uidmap block OK "newuidmap/newgidmap présents" || chk 03 uidmap block FAIL "absents :$need"
  if [ -u "$(command -v newuidmap 2>/dev/null || echo /nonexistent)" ] || getcap "$(command -v newuidmap 2>/dev/null)" 2>/dev/null | grep -q setuid; then
    chk 03 uidmap-setuid block OK "newuidmap privilégié (setuid ou capacité)"
  else chk 03 uidmap-setuid block FAIL "newuidmap sans setuid/capacité (Docker rootless impossible)"; fi
}
