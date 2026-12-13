# Step 12 — Tailscale. SOURCED. Architecture: docs/reseau-tailscale.md.
#
# One tailnet per clinic (never shared between clinics); Tailscale is a COMMON system service; each application
# has its own logical access point: a Tailscale Service (svc:<name>) served from a LOOPBACK backend
# (https+insecure://127.0.0.1:<PORT_BASE+BACKEND_PORT>), so that nothing depends on the Tailscale address being
# present at boot. The LAN access never depends on Tailscale.
#
# Server Setup: installs tailscale from pkgs.tailscale.com (key fingerprint checked), enables tailscaled, and —
# only when an auth key is supplied (hidden input or a 600 file, passed to `tailscale up --auth-key=file:…`, never
# in argv, deleted right after) — enrolls the server. It NEVER runs `tailscale serve reset`, never changes an
# existing Serve configuration, ACL, invitation or tailnet: the Serve commands of each application are PRINTED
# (and written into its access sheet) for the administrator, because a Service needs an admin approval anyway.

# shellcheck shell=bash
step_12_title() { echo "Installation et préparation de Tailscale"; }
DSS_TS_KEY_FPR=2596A99EAAB33821893C0A79458CA832957F5868
DSS_TS_KEYRING=/usr/share/keyrings/tailscale-archive-keyring.gpg

step_12_apply() {
  [ "$CFG_TAILSCALE" = install ] || { say "TAILSCALE=skip"; return 0; }
  local code; code=$(dss_os_field VERSION_CODENAME)
  if ! dss_pkg_installed tailscale; then
    if [ -f "$(dss_path "$DSS_TS_KEYRING")" ]; then
      [ "$(dss_key_fpr "$(dss_path "$DSS_TS_KEYRING")")" = "$DSS_TS_KEY_FPR" ] || die "$DSS_TS_KEYRING d'empreinte inattendue : à examiner"
    elif [ "$DSS_DRY_RUN" = 1 ]; then act "télécharger la clé du dépôt Tailscale, vérifier l'empreinte $DSS_TS_KEY_FPR" true
    else
      local tmp; tmp=$(mktemp)
      curl -fsSL --max-time 30 "https://pkgs.tailscale.com/stable/ubuntu/$code.noarmor.gpg" -o "$tmp" || { rm -f "$tmp"; die "dépôt Tailscale injoignable"; }
      [ "$(dss_key_fpr "$tmp")" = "$DSS_TS_KEY_FPR" ] || { rm -f "$tmp"; die "clé Tailscale d'empreinte inattendue : refusée"; }
      install -m 644 "$tmp" "$(dss_path "$DSS_TS_KEYRING")"; rm -f "$tmp"
    fi
    grep -rqs 'pkgs.tailscale.com' "$(dss_path /etc/apt/sources.list.d)" || \
      printf '# %s (step 12): Tailscale official repository, key %s\ndeb [signed-by=%s] https://pkgs.tailscale.com/stable/ubuntu %s main\n' \
        "${DSS_MARK#\# }" "$DSS_TS_KEY_FPR" "$DSS_TS_KEYRING" "$code" | write_file /etc/apt/sources.list.d/tailscale.list 644 -
    act "actualiser les index APT" dss_apt_env apt-get update -q
    act "installer tailscale" dss_apt_env apt-get install -y -q --no-upgrade tailscale
  else say "tailscale $(dss_pkg_version tailscale) déjà installé (non mis à niveau ici)"; fi
  local prc=0; dss_proxy_file /etc/systemd/system/tailscaled.service.d/50-dentalos-proxy.conf 644 - <<EOF || prc=$?
$DSS_MARK (step 12): optional outbound proxy (HTTPS_PROXY) for tailscaled
[Service]
Environment="HTTPS_PROXY=$CFG_HTTPS_PROXY" "HTTP_PROXY=$CFG_HTTPS_PROXY" "NO_PROXY=$(dss_proxy_no)"
EOF
  [ "$prc" = 0 ] || [ "$prc" = 10 ] || die "configuration du proxy de tailscaled impossible"
  if [ "$prc" = 10 ]; then systemctl daemon-reload
    systemctl is-active --quiet tailscaled 2>/dev/null && warn "proxy de tailscaled modifié : appliqué au prochain redémarrage de tailscaled (coupure brève de l'accès Tailscale : console ou LAN)"; fi
  systemctl is-enabled --quiet tailscaled 2>/dev/null || act "activer tailscaled" systemctl enable --now tailscaled.service

  # Enrollment: only with an auth key, never stored, never in argv.
  local state; state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState // empty' 2>/dev/null)
  if [ "$state" = Running ]; then say "Tailscale déjà connecté ($(tailscale status --json 2>/dev/null | jq -r '.Self.DNSName // empty'))"; return 0; fi
  [ "$DSS_DRY_RUN" = 1 ] && { act "enrôler le serveur dans le tailnet du cabinet (clé d'enrôlement saisie, jamais conservée)" true; return 0; }
  local kf="" tmpf=""
  if [ -n "$CFG_TAILSCALE_AUTHKEY_FILE" ]; then
    kf=$CFG_TAILSCALE_AUTHKEY_FILE; [ -f "$kf" ] || die "TAILSCALE_AUTHKEY_FILE introuvable"
    [ "$(stat -c %a "$kf")" = 600 ] && [ "$(stat -c %U "$kf")" = root ] || die "$kf doit appartenir à root, en mode 600"
  elif [ "$DSS_NONINTERACTIVE" != 1 ] && [ -t 0 ] && dss_confirm "Enrôler ce serveur dans le tailnet du cabinet maintenant (clé d'enrôlement à usage unique) ?"; then
    local k; dss_ask_secret k "Clé d'enrôlement Tailscale (tskey-auth-…, à usage unique, avec tag)"
    [[ "$k" =~ ^tskey-[A-Za-z0-9_-]+$ ]] || die "format de clé inattendu"
    tmpf=$(dss_secret_file k); k=""; kf=$tmpf
    trap 'dss_shred "$tmpf"' EXIT INT TERM
  else warn "serveur non enrôlé dans Tailscale (aucune clé fournie) : tailscale up à faire par l'administrateur"; return 0; fi
  local args=(up "--auth-key=file:$kf" "--ssh=false" "--accept-dns=$([ "$CFG_TAILSCALE_ACCEPT_DNS" = 1 ] && echo true || echo false)")
  [ -z "$CFG_TAILSCALE_HOSTNAME" ] || args+=("--hostname=$CFG_TAILSCALE_HOSTNAME")
  [ -z "$CFG_TAILSCALE_TAGS" ] || args+=("--advertise-tags=$CFG_TAILSCALE_TAGS")
  local rc=0; timeout 120 tailscale "${args[@]}" || rc=$?
  [ -z "$tmpf" ] || { dss_shred "$tmpf"; trap - EXIT INT TERM; }
  [ "$rc" = 0 ] && say "serveur enrôlé dans Tailscale" || warn "tailscale up en échec (code $rc) : réseau, clé expirée ou déjà utilisée"
}

# Commands for the administrator (printed, never executed): one Service per application, loopback backend.
dss_ts_serve_commands() { # registry in R_*
  [ -n "$R_TAILSCALE_SERVICE" ] && [ -n "$R_BACKEND_PORT" ] || return 0
  local port=$((R_PORT_BASE + R_BACKEND_PORT))
  cat <<EOF
# $R_APP_ID — Tailscale Service $R_TAILSCALE_SERVICE (backend boucle locale 127.0.0.1:$port)
# 1. console d'administration Tailscale : définir le service $R_TAILSCALE_SERVICE (port 443) et l'autoriser
#    pour le tag du serveur ; accès accordé aux seuls utilisateurs/appareils du cabinet (grants/ACL)
sudo tailscale serve --service=$R_TAILSCALE_SERVICE --https=443 https+insecure://127.0.0.1:$port
sudo tailscale serve status
# retour arrière de CE service seulement (jamais « tailscale serve reset » sur un serveur mutualisé) :
sudo tailscale serve --service=$R_TAILSCALE_SERVICE --https=443 off
EOF
}

step_12_check() {
  [ "$CFG_TAILSCALE" = install ] || { chk 12 tailscale info SKIP "Tailscale non géré (TAILSCALE=skip)"; return 0; }
  dss_pkg_installed tailscale && chk 12 tailscale-installed reco OK "tailscale $(dss_pkg_version tailscale)" || { chk 12 tailscale-installed reco FAIL "tailscale absent"; return 0; }
  [ "$(dss_key_fpr "$(dss_path "$DSS_TS_KEYRING")")" = "$DSS_TS_KEY_FPR" ] && chk 12 tailscale-repo-key reco OK "dépôt officiel, clé authentique" || chk 12 tailscale-repo-key reco WARN "clé du dépôt Tailscale non vérifiable"
  systemctl is-active --quiet tailscaled && chk 12 tailscaled reco OK "tailscaled actif" || chk 12 tailscaled reco FAIL "tailscaled inactif"
  local js st name; js=$(tailscale status --json 2>/dev/null); st=$(printf '%s' "$js" | jq -r '.BackendState // empty' 2>/dev/null)
  name=$(printf '%s' "$js" | jq -r '.Self.DNSName // empty' 2>/dev/null)
  case "$st" in Running) chk 12 tailscale-connected reco OK "connecté : ${name%.}" ;;
    NeedsLogin | NoState | Stopped) chk 12 tailscale-connected reco WARN "non enrôlé ($st) : accès distant indisponible, LAN non affecté" ;;
    *) chk 12 tailscale-connected reco WARN "état ${st:-injoignable} (LAN non affecté)" ;; esac
  [ "$(printf '%s' "$js" | jq -r '.Self.KeyExpiry // empty' 2>/dev/null)" = "" ] || chk 12 tailscale-key-expiry info INFO "expiration de clé du nœud active (désactiver pour un serveur, dans la console)"
  if tailscale funnel status 2>/dev/null | grep -qi 'funnel on'; then chk 12 tailscale-funnel block FAIL "Funnel actif : une application est publiée sur Internet"
  else chk 12 tailscale-funnel block OK "aucun Funnel (rien de publié sur Internet)"; fi
  local id ss; ss=$(tailscale serve status 2>/dev/null)
  for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
    [ -n "$R_TAILSCALE_SERVICE" ] || continue
    if printf '%s\n' "$ss" | grep -q "127.0.0.1:$((R_PORT_BASE + R_BACKEND_PORT))"; then chk 12 "$id:serve" reco OK "$R_TAILSCALE_SERVICE → boucle locale :$((R_PORT_BASE + R_BACKEND_PORT))"
    else chk 12 "$id:serve" info INFO "$R_TAILSCALE_SERVICE pas encore servi (commandes : dentalos-server-setup access-sheet $id)"; fi
  done
}
