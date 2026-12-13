# DentalOS Server Setup — application environments. SOURCED.
#
# app_prepare <definition file | ''> [KEY=value…]: prepares ONE isolated environment (layer 2): reservation in
# the registry (under the global lock), account, subordinate ranges, linger, limits, rootless engine, Compose
# self-test, boot order, backup folder, firewall rules, Tailscale commands. Idempotent: running it again keeps
# every reservation and changes only what is missing. It never installs the application itself (layer 3: its
# own installer — DentalOS Local: deploy/installer/dentalos-install.sh, modes A/B/C).
#
# Safety: an EXISTING account that is not in the registry (Sanad, another application, an older DentalOS Local instance…) is refused —
# Server Setup never takes over an environment it did not create. While a DentalOS installation, update,
# migration or restore holds its lock, the environment is left alone.

# shellcheck shell=bash

# DentalOS locks of an account (same files as app.sh selfcheck / dentalos-install.sh / dentalos-update.sh, and the
# daily backup's .backup.lock). The state folder is the profile's DLI_DIR_STATE (or DLI_ROOT/.install) when set.
dss_app_busy() { # registry in R_* → prints the lock held, returns 0 when busy
  local st="$R_HOME/dentalos/.install" l prof v
  prof=$(dss_path "$R_HOME/.config/dentalos/instance.env")
  if [ -f "$prof" ]; then
    v=$(sed -n 's/^DLI_ROOT=\(\/[^ ]*\)$/\1/p' "$prof" | tail -n 1); [ -z "$v" ] || st="$v/.install"
    v=$(sed -n 's/^DLI_DIR_STATE=\(\/[^ ]*\)$/\1/p' "$prof" | tail -n 1); [ -z "$v" ] || st=$v
  fi
  for l in "$st/.install.lock" "$st/.migrate.lock" "$st/update/.lock" "$st/.backup.lock"; do
    [ -e "$(dss_path "$l")" ] && { echo "$l"; return 0; }
  done
  return 1
}

app_prepare() {
  local def=$1; shift
  dss_load_app_def "$def" "$@"
  title "Environnement applicatif $APP_APP_ID ($APP_APP_KIND, compte $APP_APP_USER)"
  dss_engine_prereqs   # before any reservation, account or file
  local id=$APP_APP_ID existing=0
  if dss_reg_exists "$id"; then
    dss_reg_load "$id"; existing=1
    # defaults never change an environment already registered (account, Tailscale service)
    case "$DSS_APP_DEFAULTED" in *" APP_USER "*) APP_APP_USER=$R_APP_USER ;; esac
    case "$DSS_APP_DEFAULTED" in *" TAILSCALE_SERVICE "*) APP_TAILSCALE_SERVICE=$R_TAILSCALE_SERVICE ;; esac
    [ "$R_APP_USER" = "$APP_APP_USER" ] || die "$id est enregistré avec le compte $R_APP_USER (≠ $APP_APP_USER) : refusé"
    local busy; busy=$(dss_app_busy) && die "$id : opération DentalOS en cours (verrou $busy) — réessayer après"
    say "$id déjà enregistré : réservations conservées (ports $R_PORT_BASE-$R_PORT_END, sous-réseau $R_SUBNET_PREFIX, pool $R_DOCKER_POOL)"
  else
    local o; for o in $(dss_reg_ids); do dss_reg_load "$o" && [ "$R_APP_USER" = "$APP_APP_USER" ] && die "le compte $APP_APP_USER appartient déjà à l'application $o"; done
    dss_user_exists "$APP_APP_USER" && die "le compte $APP_APP_USER existe déjà hors du registre (autre application ?) : jamais repris par Server Setup — choisir un autre APP_USER"
    dss_reg_blank
  fi
  [ "$APP_APP_KIND" != dentalos-local ] || app_dentalos_requirements "$existing"
  # Reservations (only what is not reserved yet).
  if [ "$existing" = 0 ]; then
    R_APP_ID=$id; R_STATUS=reserved
    # DentalOS Local: standard base 57400 (STD-04) when its block is free, otherwise a block of the pool.
    if [ "$APP_PORT_BASE" = auto ] && [ "$APP_APP_KIND" = dentalos-local ] && dss_port_block_free 57400; then R_PORT_BASE=57400
    elif [ "$APP_PORT_BASE" = auto ]; then R_PORT_BASE=$(dss_alloc_port_base) || die "aucun bloc de 100 ports libre dans $CFG_PORT_POOL"
      [ "$APP_APP_KIND" != dentalos-local ] || say "bloc standard 57400-57499 occupé : bloc $R_PORT_BASE attribué (alternative automatique)"
    else dss_port_block_free "$APP_PORT_BASE" || die "PORT_BASE $APP_PORT_BASE : bloc déjà réservé ou port en écoute (conflit)"; R_PORT_BASE=$APP_PORT_BASE; fi
    R_PORT_END=$((R_PORT_BASE + 99))
    local eph; eph=$(dss_eph_unreserved "$R_PORT_BASE" "$R_PORT_END")
    [ -z "$eph" ] || warn "ports $eph dans la plage des ports éphémères ($(dss_eph_range | tr ' ' '-')), non réservés : à réserver par l'administrateur (réglage global, jamais fait par Server Setup) : $(dss_eph_command "$eph")"
    if [ "$APP_SUBNET_PREFIX" = auto ]; then R_SUBNET_PREFIX=$(dss_alloc_subnet_prefix) || die "aucun préfixe de sous-réseau libre dans $CFG_SUBNET_POOL"
    else dss_prefix_free "$APP_SUBNET_PREFIX" || die "SUBNET_PREFIX $APP_SUBNET_PREFIX déjà utilisé ou chevauchant un réseau de l'hôte"; R_SUBNET_PREFIX=$APP_SUBNET_PREFIX; fi
    case "$APP_DOCKER_POOL" in
      auto) R_DOCKER_POOL=$(dss_alloc_docker_pool) || die "aucun pool d'adresses Docker libre (10.200-10.239)" ;;
      keep) R_DOCKER_POOL=keep ;;
      *) dss_docker_pool_free "$APP_DOCKER_POOL" || die "DOCKER_POOL $APP_DOCKER_POOL chevauche un autre pool ou un réseau de l'hôte"; R_DOCKER_POOL=$APP_DOCKER_POOL ;;
    esac
  fi
  if [ -n "$APP_TAILSCALE_SERVICE" ]; then
    local owner; owner=$( (for t in $(dss_reg_ids); do [ "$t" != "$id" ] && dss_reg_load "$t" && [ "$R_TAILSCALE_SERVICE" = "$APP_TAILSCALE_SERVICE" ] && echo "$t"; done) )
    [ -z "$owner" ] || die "$APP_TAILSCALE_SERVICE déjà attribué à $owner : TAILSCALE_SERVICE=svc:<autre nom>, ou TAILSCALE_SERVICE= pour aucun (DentalOS Installer 93632e0 et suivants)"
  fi
  # Desired settings (may change between runs: limits, exposure, access).
  R_APP_ID=$id; R_APP_KIND=$APP_APP_KIND; R_APP_USER=$APP_APP_USER; R_APP_DESCRIPTION=$APP_APP_DESCRIPTION
  R_MEMORY_MAX=$APP_MEMORY_MAX; R_CPU_QUOTA=$APP_CPU_QUOTA; R_TASKS_MAX=$APP_TASKS_MAX
  R_EXPOSE=$APP_EXPOSE; R_BACKEND_PORT=$APP_BACKEND_PORT; R_TAILSCALE_SERVICE=$APP_TAILSCALE_SERVICE
  R_BACKUP_DAILY_GB=$APP_BACKUP_DAILY_GB; R_DISK_BUDGET_GB=$APP_DISK_BUDGET_GB
  if [ -n "$APP_BIND_ADDRESSES" ]; then R_BIND_ADDRESSES=$APP_BIND_ADDRESSES
  elif printf '%s' "$APP_EXPOSE" | grep -q ':lan\|/tcp$\|/udp$'; then R_BIND_ADDRESSES=$(dss_lan_ip); else R_BIND_ADDRESSES=""; fi
  [ -n "$R_BIND_ADDRESSES" ] || ! printf '%s' "$APP_EXPOSE" | grep -q 'lan' || warn "adresse LAN du serveur indéterminée (SERVER_LAN_IP) : exposition LAN sans adresse"
  R_SERVICES=""   # filled once the UID is known (a registry value never holds a placeholder)
  local tmp_uid=${R_UID:-}
  [ "$DSS_DRY_RUN" = 1 ] || dss_reg_write "$id"   # reservation recorded before any account change (resume)

  app_account_setup
  R_SERVICES="user@$R_UID.service,user:docker.service$([ -n "$R_BIND_ADDRESSES" ] && printf ',dentalos-wait-addresses@%s.service' "$id")"
  [ "$DSS_DRY_RUN" = 1 ] || dss_reg_write "$id"
  [ -z "$tmp_uid" ] || [ "$tmp_uid" = "$R_UID" ] || die "$id : UID $R_UID ≠ registre $tmp_uid"
  if [ "$DSS_DRY_RUN" = 1 ] && [ "$R_UID" = "<uid>" ]; then
    say "[simulation] suite (moteur rootless, autotest Compose, démarrage, sauvegardes, pare-feu) après création du compte"
    app_print_summary; return 0
  fi
  app_engine_setup
  app_compose_selftest
  app_systemd_setup
  [ -z "$CFG_EXTERNAL_DISK_UUID" ] || DSS_IN_PREPARE=1 app_storage_setup
  app_firewall_apply
  R_STATUS=prepared
  [ "$DSS_DRY_RUN" = 1 ] || dss_reg_write "$id"
  [ "$R_APP_KIND" != dentalos-local ] || dss_state_set "backup_exempt_$id" "${APP_BACKUP_EXEMPT:-none}"
  app_handoff_write
  app_print_summary
}

# DentalOS Local client requirements, checked before any reservation or account change (A8, A14, STD-09):
# a backup SSD at /mnt/dentalos-backup (a laboratory without a disk: BACKUP_EXEMPT=lab, journaled), and an SSH key for
# the application account (the installer runs in a direct SSH session of that account, with its systemd user bus).
app_dentalos_requirements() { # <existing 0|1>
  if [ "$APP_BACKUP_EXEMPT" = lab ]; then
    warn "$APP_APP_ID : exemption LABORATOIRE du disque de sauvegarde (BACKUP_EXEMPT=lab) — interdite chez un client ; installateur : --lab 1"
  else
    [ -n "$CFG_EXTERNAL_DISK_UUID" ] || die "$APP_APP_ID : disque de sauvegarde externe obligatoire pour DentalOS Local (EXTERNAL_DISK_UUID, étape 11 ; candidats : storage disks). Laboratoire uniquement : BACKUP_EXEMPT=lab"
    [ "$CFG_BACKUP_MOUNT" = /mnt/dentalos-backup ] || die "$APP_APP_ID : BACKUP_MOUNT=$CFG_BACKUP_MOUNT refusé — DentalOS Installer exige /mnt/dentalos-backup/<compte> (STD-09) ; remettre la valeur par défaut avec l'éditeur (configuration et ligne de /etc/fstab)"
  fi
  if [ "$1" = 0 ]; then
    [ -n "$APP_SSH_PUBKEY_FILE" ] || die "$APP_APP_ID : SSH_PUBKEY_FILE obligatoire pour DentalOS Local (l'installateur se lance dans une session SSH directe du compte $APP_APP_USER, par clé)"
  else
    [ -n "$APP_SSH_PUBKEY_FILE" ] || [ -s "$(dss_path "$R_HOME/.ssh/authorized_keys")" ] || die "$APP_APP_ID : aucune clé SSH pour $R_APP_USER — SSH_PUBKEY_FILE obligatoire pour DentalOS Local"
  fi
}

# Firewall rules of ONE application, only when UFW is already managed by Server Setup and active.
app_firewall_apply() {
  [ "$CFG_FIREWALL" = ufw ] || return 0
  LC_ALL=C ufw status 2>/dev/null | grep -q '^Status: active' || { say "pare-feu inactif : règles de $R_APP_ID appliquées à l'étape 09"; return 0; }
  local r rules; rules=$(dss_fw_rules) || die "registre illisible : règles de pare-feu non modifiées"
  while IFS= read -r r; do
    case "$r" in *"'dss:$R_APP_ID "*) if [ "$DSS_DRY_RUN" = 1 ]; then act "règle" ufw $r; else dss_ufw_rule "$r" || die "règle refusée par ufw : $r"; fi ;; esac
  done <<< "$rules"
}

# Parameters handed over to the application installer (no secret): ~/.config/dentalos-server/handoff.env (644).
# Version 1. DSS_DOCKER_POOL is omitted in « keep » mode (no pool reserved): every installer that reads a handoff
# accepts its absence, while the value « keep » is refused by those older than DentalOS Local 5600caa.
app_handoff_write() {
  local f="$R_HOME/.config/dentalos-server/handoff.env"
  dss_mkdir "$R_HOME/.config" 700 "$R_APP_USER:$R_APP_USER"; dss_mkdir "$R_HOME/.config/dentalos-server" 755 "$R_APP_USER:$R_APP_USER"
  write_file "$f" 644 "$R_APP_USER:$R_APP_USER" <<EOF
$DSS_MARK — parameters reserved for this environment (no secret). Contract: docs/contrat-installateurs.md
DSS_HANDOFF_VERSION=1
DSS_APP_ID=$R_APP_ID
DSS_APP_KIND=$R_APP_KIND
DSS_USER=$R_APP_USER
DSS_PORT_BASE=$R_PORT_BASE
DSS_PORT_END=$R_PORT_END
DSS_SUBNET_PREFIX=$R_SUBNET_PREFIX
$([ "$R_DOCKER_POOL" = keep ] || printf 'DSS_DOCKER_POOL=%s' "$R_DOCKER_POOL")
DSS_BIND_ADDRESSES=$R_BIND_ADDRESSES
DSS_TAILSCALE_SERVICE=$R_TAILSCALE_SERVICE
DSS_PUBLIC_URL=$(dss_app_public_url)
DSS_BACKUP_DIR=$R_BACKUP_DIR
DSS_MEMORY_MAX=$R_MEMORY_MAX
DSS_CPU_QUOTA=$R_CPU_QUOTA
EOF
}

dss_app_public_url() { # https://<service>.<tailnet> when both are known
  [ -n "$R_TAILSCALE_SERVICE" ] && [ -n "$CFG_TAILNET_NAME" ] && printf 'https://%s.%s' "${R_TAILSCALE_SERVICE#svc:}" "$CFG_TAILNET_NAME"
  return 0
}

# Next command for the application's own installer (printed only).
app_next_steps() {
  case "$R_APP_KIND" in
    dentalos-local)
      local lab="" ex=${APP_BACKUP_EXEMPT-$(dss_state_get "backup_exempt_$R_APP_ID")}; [ "$ex" != lab ] || lab=" --lab 1"
      cat <<EOF
Installation de DentalOS Local par son installateur (JAMAIS par Server Setup), avec le kit signé et le paquet de
version, dans une session SSH DIRECTE du compte $R_APP_USER (ni sudo -iu, ni su : bus systemd utilisateur requis) :
  ssh $R_APP_USER@<adresse du serveur>
  bash <kit>/deploy/installer/dentalos-install.sh init-profile --from-handoff --environment PROD$lab
  bash <kit>/deploy/installer/dentalos-install.sh preflight
  bash <kit>/deploy/installer/dentalos-install.sh install --mode new --release <dossier du paquet> --clinic-config <clinic.json>
  # reprise d'un cabinet (mode B) : … install --mode recovery --release <dossier du paquet> \\
  #   --backup-manifest <fichier .manifest.json> --recovery-package <dossier> --admin-email <e-mail>
Ni clonage ni compilation chez le client. Le script de préparation administrateur de DentalOS Local n'est PAS à
relancer : Server Setup a préparé le compte. Pare-feu : activé APRÈS la recette (sudo dentalos-server-setup firewall enable).
EOF
      ;;
    witness) echo "Application témoin : sudo dentalos-server-setup app witness-deploy $R_APP_ID (tests de coexistence)" ;;
    *) echo "Installer l'application par SA procédure, sous le compte $R_APP_USER, avec DOCKER_HOST=unix://$R_DOCKER_SOCK et les ports $R_PORT_BASE-$R_PORT_END." ;;
  esac
}

app_print_summary() {
  cat <<EOF

  Environnement $R_APP_ID : compte $R_APP_USER (uid ${R_UID:-?}), subuid/subgid ${R_SUBUID_START:-?}/${R_SUBGID_START:-?} (+$DSS_SUB_SIZE)
  Docker rootless : ${R_DOCKER_SOCK:-?} (pool $R_DOCKER_POOL) — ports $R_PORT_BASE-$R_PORT_END — sous-réseau $R_SUBNET_PREFIX.0/24
  Exposition : ${R_EXPOSE:-aucune (boucle locale)}${R_BIND_ADDRESSES:+ sur $R_BIND_ADDRESSES} — plafonds $R_MEMORY_MAX / $R_CPU_QUOTA
  Sauvegardes : ${R_BACKUP_DIR:-$([ -n "$CFG_EXTERNAL_DISK_UUID" ] && echo "$CFG_BACKUP_MOUNT/$(dss_backup_name) (créé à la préparation)" || echo 'disque externe non configuré')}${R_TAILSCALE_SERVICE:+ — Tailscale : $R_TAILSCALE_SERVICE}
EOF
  [ -z "$R_TAILSCALE_SERVICE" ] || { echo; dss_ts_serve_commands | sed 's/^/  /'; }
  echo; app_next_steps | sed 's/^/  /'
}

app_verify() { # <id> [--selftest]
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  [ "${2:-}" != --selftest ] || app_compose_selftest
  DSS_CHK=()
  app_account_check; app_engine_check; app_systemd_check
  local st; st=$(cat "$(dss_path "$DSS_VAR/state/selftest-$1")" 2>/dev/null)
  case "$st" in OK*) chk 05 "$1:selftest" reco OK "autotest Compose réussi" ;; *) chk 05 "$1:selftest" reco WARN "autotest Compose : ${st:-jamais exécuté}" ;; esac
  dss_conflicts
  local v; v=$(dss_verdict); printf '\n%s : %s\n' "$1" "$v"
  case "$v" in READY) return 0 ;; "READY WITH WARNINGS") return "$EX_WARN" ;; *) return "$EX_NOT_READY" ;; esac
}

app_list() { dss_inventory_text; echo; echo "PORTS RÉSERVÉS ET EXPOSÉS"; local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && printf '  %-16s bloc %s-%s  exposés: %s  backend Tailscale: %s\n' "$id" "$R_PORT_BASE" "$R_PORT_END" "${R_EXPOSE:--}" "$([ -n "$R_BACKEND_PORT" ] && echo "127.0.0.1:$((R_PORT_BASE + R_BACKEND_PORT))" || echo -)"; done; }

# Targeted uninstallation PLAN: printed, never executed. Backups are never part of it.
app_uninstall_plan() {
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  # an rc.4 folder named after the identifier, kept by step 11, is kept here too
  [ "$R_APP_KIND" != dentalos-local ] || [ "$R_BACKUP_DIR" = "$CFG_BACKUP_MOUNT/$R_APP_ID" ] || [ ! -d "$(dss_path "$CFG_BACKUP_MOUNT/$R_APP_ID")" ] \
    || R_BACKUP_DIR="${R_BACKUP_DIR:+$R_BACKUP_DIR et }$CFG_BACKUP_MOUNT/$R_APP_ID (ancien dossier rc.4)"
  cat <<EOF
# PLAN de désinstallation ciblée de $R_APP_ID — NON exécuté. Relire, puis exécuter ligne par ligne, avec autorisation.
# Ne touche à AUCUNE autre application. Les SAUVEGARDES ($R_BACKUP_DIR) sont CONSERVÉES (suppression = décision séparée).
# 1. Arrêter l'application par SA procédure (DentalOS : dentalos-install.sh uninstall-plan, en $R_APP_USER).
sudo -u $R_APP_USER XDG_RUNTIME_DIR=/run/user/$R_UID systemctl --user disable --now docker.service
sudo loginctl disable-linger $R_APP_USER
sudo systemctl disable dentalos-wait-addresses@$R_APP_ID.service
sudo rm -f /etc/systemd/system/user@$R_UID.service.d/10-dentalos-wait.conf /etc/systemd/system/user-$R_UID.slice.d/50-dentalos-server-setup.conf
sudo systemctl daemon-reload
EOF
  local r; while IFS= read -r r; do case "$r" in *"'dss:$R_APP_ID "*) echo "sudo ufw delete $r" ;; esac; done < <(dss_fw_rules)
  [ -z "$R_TAILSCALE_SERVICE" ] || echo "sudo tailscale serve --service=$R_TAILSCALE_SERVICE --https=443 off   # jamais « serve reset »"
  cat <<EOF
# 2. IRRÉVERSIBLE — supprime le compte ET son dossier (données Docker, volumes, secrets de l'application) :
sudo userdel -r $R_APP_USER
sudo usermod --del-subuids $R_SUBUID_START-$((R_SUBUID_START + R_SUBUID_COUNT - 1)) --del-subgids $R_SUBGID_START-$((R_SUBGID_START + R_SUBGID_COUNT - 1)) $R_APP_USER   # avant userdel si le compte existe encore
sudo rm /etc/dentalos-server/registry/$R_APP_ID.env
EOF
}
