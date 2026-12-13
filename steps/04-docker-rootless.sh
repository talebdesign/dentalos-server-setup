# Step 04 — rootless Docker. SOURCED.
# Server part (this step): Docker's official apt repository (key fingerprint checked), packages, nf_tables module,
# AppArmor profile for rootlesskit, policy for the SYSTEM daemon. Application part (app_engine_setup, called when
# an application environment is prepared — step 06 / `app add`): one rootless daemon per application account.
#
# Same rules as the administrator script of the DentalOS Local installer: the system daemon is
# disabled only when Server Setup installed it itself; a system daemon that was ALREADY running (other
# applications) is never stopped, reconfigured or upgraded. Application accounts never join the docker group.
# Every docker command targets ONE explicit socket (dss_as_user sets DOCKER_HOST): never an ambiguous call.

# shellcheck shell=bash
step_04_title() { echo "Installation de Docker rootless"; }

DSS_DOCKER_KEY_URL=https://download.docker.com/linux/ubuntu/gpg
DSS_DOCKER_KEY_FPR=9DC858229FC7DD38854AE2D88D81803C0EBFCD88
DSS_DOCKER_KEYRING=/etc/apt/keyrings/docker.asc
DSS_DOCKER_SOURCES=/etc/apt/sources.list.d/docker.sources
DSS_DOCKER_PKGS="docker-ce docker-ce-cli containerd.io docker-ce-rootless-extras docker-compose-plugin docker-buildx-plugin"

dss_key_fpr() { gpg --show-keys --with-colons "$1" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }'; }

step_04_apply() {
  # « Pre-existing system Docker » = an engine package installed, or the unit enabled or running, BEFORE Server Setup
  # (not only « running »: a stopped or socket-activated daemon of other applications must be left alone too).
  local was_active=0 p
  for p in docker-ce docker.io docker-engine moby-engine podman-docker; do dss_pkg_installed "$p" && was_active=1; done
  systemctl is-enabled --quiet docker.service 2>/dev/null && was_active=1
  systemctl is-active --quiet docker.service 2>/dev/null && was_active=1
  systemctl is-active --quiet docker.socket 2>/dev/null && was_active=1
  [ -f "$(dss_path "$DSS_VAR/state/system-docker-before")" ] || {
    [ "$DSS_DRY_RUN" = 1 ] || { mkdir -p "$(dss_path "$DSS_VAR/state")"; echo "$was_active" > "$(dss_path "$DSS_VAR/state/system-docker-before")"; }
  }

  # Repository key, by fingerprint.
  if [ -f "$(dss_path "$DSS_DOCKER_KEYRING")" ]; then
    local fpr; fpr=$(dss_key_fpr "$(dss_path "$DSS_DOCKER_KEYRING")")
    [ "$fpr" = "$DSS_DOCKER_KEY_FPR" ] || die "$DSS_DOCKER_KEYRING d'empreinte ${fpr:-illisible} (attendu $DSS_DOCKER_KEY_FPR) : à examiner"
    say "clé du dépôt Docker présente, empreinte vérifiée"
  elif [ "$DSS_DRY_RUN" = 1 ]; then
    act "télécharger la clé du dépôt Docker, vérifier l'empreinte $DSS_DOCKER_KEY_FPR, l'installer" true
  else
    local tmp; tmp=$(mktemp)
    curl -fsSL --max-time 30 "$DSS_DOCKER_KEY_URL" -o "$tmp" || { rm -f "$tmp"; die "clé Docker injoignable ($DSS_DOCKER_KEY_URL)"; }
    [ "$(dss_key_fpr "$tmp")" = "$DSS_DOCKER_KEY_FPR" ] || { rm -f "$tmp"; die "clé Docker téléchargée d'empreinte inattendue : refusée"; }
    install -d -m 755 "$(dss_path /etc/apt/keyrings)"; install -m 644 "$tmp" "$(dss_path "$DSS_DOCKER_KEYRING")"; rm -f "$tmp"
    say "clé du dépôt Docker installée (empreinte $DSS_DOCKER_KEY_FPR vérifiée)"
  fi
  if grep -rqs 'download.docker.com/linux/ubuntu' "$(dss_path /etc/apt/sources.list)" "$(dss_path /etc/apt/sources.list.d)"; then
    say "dépôt Docker déjà déclaré (conservé)"
  else
    write_file "$DSS_DOCKER_SOURCES" 644 - <<EOF
$DSS_MARK (step 04): Docker official repository, key fingerprint $DSS_DOCKER_KEY_FPR.
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(dss_os_field VERSION_CODENAME)
Components: stable
Architectures: amd64
Signed-By: $DSS_DOCKER_KEYRING
EOF
  fi

  local missing=""
  for p in $DSS_DOCKER_PKGS; do dss_pkg_installed "$p" || missing+=" $p"; done
  # Ubuntu's own engine conflicts with Docker's packages: installing them would REMOVE it (and stop its containers).
  for p in docker.io podman-docker containerd runc; do
    dss_pkg_installed "$p" && die "paquet $p (moteur Docker d'Ubuntu) installé : les paquets officiels Docker le retireraient, avec les conteneurs d'autres applications — refusé, à traiter avec leurs responsables"
  done
  if [ -n "$missing" ]; then
    act "actualiser les index APT" dss_apt_env apt-get update -q
    local sim
    # shellcheck disable=SC2086
    sim=$(apt-get -s install --no-upgrade $missing 2>/dev/null)
    if printf '%s\n' "$sim" | grep -q '^Remv '; then
      die "installer$missing retirerait des paquets ($(printf '%s\n' "$sim" | awk '/^Remv / { printf "%s ", $2 }')) : refusé"
    fi
    if [ "$was_active" = 1 ] && printf '%s\n' "$sim" | grep -Eq '^Inst (docker-ce|docker-ce-cli|containerd\.io) \['; then
      die "installer$missing mettrait à niveau le moteur Docker SYSTÈME déjà présent (autres applications, redémarrage) : refusé — à planifier avec leurs responsables"
    fi
    # shellcheck disable=SC2086
    act "installer :$missing (dépôt officiel Docker, aucune mise à niveau)" dss_apt_env apt-get install -y -q --no-upgrade $missing
  else say "paquets Docker déjà installés"; fi

  # The system daemon: disabled only when it was not running before Server Setup.
  local before; before=$(cat "$(dss_path "$DSS_VAR/state/system-docker-before")" 2>/dev/null || echo "$was_active")
  if [ "$before" = 1 ]; then
    say "le démon Docker SYSTÈME était déjà actif (autres applications) : laissé tel quel, non modifié"
  elif systemctl is-enabled --quiet docker.service 2>/dev/null || systemctl is-active --quiet docker.service 2>/dev/null || systemctl is-active --quiet docker.socket 2>/dev/null; then
    act "désactiver le démon Docker système installé par Server Setup (rootless uniquement)" systemctl disable --now docker.service docker.socket
  fi

  # nf_tables (rootless Docker refuses to install without it).
  if grep -q '^nf_tables ' "$(dss_path /proc/modules)" 2>/dev/null || grep -qs '/nf_tables.ko' "$(dss_path "/lib/modules/$(uname -r)/modules.builtin")"; then
    say "module nf_tables présent"
  else
    act "charger le module nf_tables" modprobe nf_tables
  fi
  [ -f "$(dss_path /etc/modules-load.d/dentalos-rootless.conf)" ] || printf '%s (step 04): rootless Docker (iptables-nft)\nnf_tables\n' "$DSS_MARK" \
    | write_file /etc/modules-load.d/dentalos-server-setup.conf 644 -

  # AppArmor: Ubuntu 24.04 restricts unprivileged user namespaces; allow them to the packaged rootlesskit only.
  local restrict; restrict=$(cat "$(dss_path /proc/sys/kernel/apparmor_restrict_unprivileged_userns)" 2>/dev/null || echo 0)
  if [ "$restrict" != 1 ]; then say "AppArmor : restriction des espaces de noms inactive, aucun profil requis"
  elif grep -qs '/usr/bin/rootlesskit flags=(unconfined)' "$(dss_path /etc/apparmor.d/rootlesskit)"; then say "AppArmor : profil rootlesskit déjà présent"
  else
    write_file /etc/apparmor.d/rootlesskit 644 - < "$DSS_HOME/share/apparmor/rootlesskit"
    act "charger le profil AppArmor rootlesskit" apparmor_parser -r "$(dss_path /etc/apparmor.d/rootlesskit)"
  fi
}

# ---- Application engine ----------------------------------------------------------------------------------------
# Prerequisites of steps 03-04, checked BEFORE any reservation or account (app_prepare) and again here: a clear
# refusal instead of a failure deep inside dockerd-rootless-setuptool.sh. In simulation: a warning in the preview.
dss_engine_prereqs() {
  local p miss=""
  for p in uidmap dbus-user-session slirp4netns docker-ce-rootless-extras docker-ce-cli; do dss_pkg_installed "$p" || miss+=" $p"; done
  [ -z "$miss" ] && return 0
  local msg="prérequis absents :$miss — exécuter d'abord la préparation (menu 2) ou les étapes 03 et 04 (dentalos-server-setup step 03 ; step 04)"
  if [ "$DSS_DRY_RUN" = 1 ]; then warn "$msg"; return 0; fi
  die "$msg"
}

# app_engine_setup <id>: the rootless daemon of the application account (registry loaded in R_*).
app_engine_setup() {
  local u=$R_APP_USER uid=$R_UID home=$R_HOME p miss=""
  dss_engine_prereqs
  # Docker daemon configuration of the account: log rotation + its OWN default address pool (networks created by
  # Docker never overlap the LAN or another application). An existing file (written by the application's own tools) is kept.
  local dj="$home/.config/docker/daemon.json"
  if [ -f "$(dss_path "$dj")" ]; then
    grep -q default-address-pools "$(dss_path "$dj")" || [ "$R_DOCKER_POOL" = keep ] || warn "$dj existe sans « default-address-pools » : conservé (pools Docker par défaut, à vérifier)"
  elif [ "$R_DOCKER_POOL" = keep ] && [ "$R_APP_KIND" = dentalos-local ]; then
    # pools kept as they are (DOCKER_POOL=keep); only the containerd image store required by the installer
    dss_mkdir "$home/.config" 700 "$u:$u"; dss_mkdir "$home/.config/docker" 700 "$u:$u"
    write_file "$dj" 644 "$u:$u" <<EOF
{ "log-driver": "local", "log-opts": { "max-size": "10m", "max-file": "5" },
  "features": { "containerd-snapshotter": true } }
EOF
  elif [ "$R_DOCKER_POOL" != keep ]; then
    dss_mkdir "$home/.config" 700 "$u:$u"; dss_mkdir "$home/.config/docker" 700 "$u:$u"
    # DentalOS Local: containerd image store (image identity = signed digest), required by its commercial installer.
    local feat=""; [ "$R_APP_KIND" != dentalos-local ] || feat=$',
  "features": { "containerd-snapshotter": true }'
    write_file "$dj" 644 "$u:$u" <<EOF
{ "log-driver": "local", "log-opts": { "max-size": "10m", "max-file": "5" },
  "default-address-pools": [ { "base": "$R_DOCKER_POOL", "size": 24 } ]$feat }
EOF
  fi
  # Optional outbound proxy for the image pulls of this account's daemon (user unit drop-in).
  local prc=0 sd
  for sd in "$home/.config/systemd" "$home/.config/systemd/user" "$home/.config/systemd/user/docker.service.d"; do
    [ -d "$(dss_path "$sd")" ] || [ -z "$CFG_HTTPS_PROXY" ] || dss_mkdir "$sd" 755 "$u:$u"; done
  dss_proxy_file "$home/.config/systemd/user/docker.service.d/50-dentalos-proxy.conf" 644 "$u:$u" <<EOF || prc=$?
$DSS_MARK (step 04): optional outbound proxy (HTTPS_PROXY) for image pulls
[Service]
Environment="HTTPS_PROXY=$CFG_HTTPS_PROXY" "HTTP_PROXY=$CFG_HTTPS_PROXY" "NO_PROXY=$(dss_proxy_no)"
EOF
  [ "$prc" = 0 ] || [ "$prc" = 10 ] || die "configuration du proxy du démon Docker de $u impossible"
  if [ "$DSS_DRY_RUN" = 1 ]; then
    act "démarrer le gestionnaire systemd de $u (linger)" systemctl start "user@$uid.service"
    act "installer le démon Docker rootless de $u" dss_as_user "$u" dockerd-rootless-setuptool.sh install
    return 0
  fi
  systemctl start "user@$uid.service"
  local i; for i in $(seq 1 30); do [ -S "/run/user/$uid/bus" ] && break; sleep 1; done
  [ -S "/run/user/$uid/bus" ] || die "session systemd de $u indisponible (/run/user/$uid/bus)"
  if dss_as_user "$u" docker info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -q rootless; then
    say "démon Docker rootless de $u déjà actif (/run/user/$uid/docker.sock)"
    if [ "$prc" = 10 ]; then dss_as_user "$u" systemctl --user daemon-reload
      warn "proxy du démon Docker de $u modifié : appliqué au prochain redémarrage de son docker.service (en $u : systemctl --user restart docker, hors activité)"; fi
  else
    act "installer le démon Docker rootless de $u" dss_as_user "$u" dockerd-rootless-setuptool.sh install
  fi
  act "activer le démon rootless de $u au démarrage" dss_as_user "$u" systemctl --user enable docker.service
  for i in $(seq 1 30); do dss_as_user "$u" docker info >/dev/null 2>&1 && return 0; sleep 1; done
  die "le démon Docker rootless de $u ne répond pas après 30 s (journalctl --user -u docker, en $u)"
}

app_engine_check() { # registry in R_*
  local u=$R_APP_USER uid=$R_UID g
  for g in $(id -Gn "$u" 2>/dev/null); do case "$g" in docker | sudo | adm | lxd | wheel) chk 04 "$R_APP_ID:groups" block FAIL "$u appartient au groupe $g (interdit)"; return ;; esac; done
  chk 04 "$R_APP_ID:groups" block OK "$u hors des groupes docker/sudo/adm/lxd"
  if dss_as_user "$u" docker info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -q rootless; then
    chk 04 "$R_APP_ID:engine" block OK "démon rootless actif ($R_DOCKER_SOCK)"
  else chk 04 "$R_APP_ID:engine" block FAIL "démon rootless de $u injoignable ($R_DOCKER_SOCK)"; return; fi
  local root; root=$(dss_as_user "$u" docker info --format '{{.DockerRootDir}}' 2>/dev/null)
  case "$root" in "$R_HOME"/*) chk 04 "$R_APP_ID:data-root" block OK "données Docker dans $root" ;;
    *) chk 04 "$R_APP_ID:data-root" block FAIL "données Docker hors du compte : ${root:-?}" ;; esac
  if dss_as_user "$u" systemctl --user is-enabled --quiet docker.service 2>/dev/null; then chk 04 "$R_APP_ID:engine-boot" block OK "docker.service (utilisateur) activé au démarrage"
  else chk 04 "$R_APP_ID:engine-boot" block FAIL "docker.service (utilisateur) non activé"; fi
  local ctx; ctx=$(dss_as_user "$u" docker context inspect rootless --format '{{.Endpoints.docker.Host}}' 2>/dev/null)
  if [ "$ctx" = "unix:///run/user/$uid/docker.sock" ]; then chk 04 "$R_APP_ID:context" reco OK "contexte rootless → $ctx"
  else chk 04 "$R_APP_ID:context" reco WARN "contexte « rootless » absent ou différent (${ctx:-absent}) : les scripts fixent DOCKER_HOST"; fi
  # Owner = the account, no permission for « others » (Docker may add the sticky bit: 1660).
  local sockown sockmode; read -r sockown sockmode <<< "$(stat -c '%U %a' "/run/user/$uid/docker.sock" 2>/dev/null)"
  if [ "$sockown" = "$u" ] && [[ "$sockmode" =~ ^[0-7]+$ ]] && [ $(( 8#$sockmode & 7 )) -eq 0 ]; then chk 04 "$R_APP_ID:socket" block OK "socket réservé à $u ($sockmode, /run/user/$uid en 700)"
  else chk 04 "$R_APP_ID:socket" block FAIL "socket : ${sockown:-absent} ${sockmode} (attendu propriétaire $u, sans accès des autres)"; fi
  local pools; pools=$(dss_as_user "$u" docker info --format '{{json .DefaultAddressPools}}' 2>/dev/null)
  case "$pools" in *"${R_DOCKER_POOL%%/*}"*) chk 04 "$R_APP_ID:address-pool" reco OK "pool d'adresses $R_DOCKER_POOL" ;;
    *) chk 04 "$R_APP_ID:address-pool" reco WARN "pool d'adresses par défaut de Docker (peut chevaucher le LAN)" ;; esac
  # DentalOS Local (commercial installer) requires the containerd image store (default of Docker Engine >= 29 on a
  # fresh install; an engine upgraded from an older version may still use the classic store).
  if [ "$R_APP_KIND" = dentalos-local ]; then
    local store; store=$(dss_as_user "$u" docker info --format '{{json .DriverStatus}}' 2>/dev/null)
    case "$store" in *io.containerd.snapshotter*) chk 04 "$R_APP_ID:image-store" reco OK "magasin d'images containerd (exigé par l'installateur DentalOS Local)" ;;
      *) chk 04 "$R_APP_ID:image-store" block FAIL "magasin d'images Docker classique : l'installateur commercial DentalOS Local exige le magasin containerd (Docker Engine ≥ 29, « features.containerd-snapshotter » dans ~/.config/docker/daemon.json)" ;; esac
  fi
}

step_04_check() {
  local p miss=""
  for p in $DSS_DOCKER_PKGS uidmap dbus-user-session slirp4netns; do dss_pkg_installed "$p" || miss+=" $p"; done
  [ -z "$miss" ] && chk 04 docker-packages block OK "docker-ce $(dss_pkg_version docker-ce | cut -d: -f2 | cut -d~ -f1), rootless-extras présents" || chk 04 docker-packages block FAIL "absents :$miss"
  if [ -f "$(dss_path "$DSS_DOCKER_KEYRING")" ]; then
    [ "$(dss_key_fpr "$(dss_path "$DSS_DOCKER_KEYRING")")" = "$DSS_DOCKER_KEY_FPR" ] && chk 04 docker-repo-key block OK "clé du dépôt Docker authentique" || chk 04 docker-repo-key block FAIL "clé du dépôt Docker d'empreinte inattendue"
  fi
  [ -x "$(dss_path /usr/bin/rootlesskit)" ] && chk 04 rootlesskit block OK "/usr/bin/rootlesskit" || chk 04 rootlesskit block FAIL "rootlesskit absent"
  local restrict; restrict=$(cat "$(dss_path /proc/sys/kernel/apparmor_restrict_unprivileged_userns)" 2>/dev/null || echo 0)
  if [ "$restrict" != 1 ]; then chk 04 apparmor-rootlesskit block OK "restriction userns inactive"
  elif grep -qs '/usr/bin/rootlesskit' "$(dss_path /etc/apparmor.d/rootlesskit)"; then chk 04 apparmor-rootlesskit block OK "profil AppArmor rootlesskit"
  else chk 04 apparmor-rootlesskit block FAIL "restriction userns active sans profil rootlesskit"; fi
  local before; before=$(cat "$(dss_path "$DSS_VAR/state/system-docker-before")" 2>/dev/null || echo "?")
  if systemctl is-active --quiet docker.service 2>/dev/null; then
    if [ "$before" = 1 ]; then chk 04 system-docker info INFO "démon Docker système actif, préexistant (autres applications) : non modifié"
    else chk 04 system-docker reco WARN "démon Docker système actif alors que Server Setup l'avait désactivé : à examiner"; fi
  else chk 04 system-docker info OK "démon Docker système inactif (rootless uniquement)"; fi
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_engine_check; done
}
