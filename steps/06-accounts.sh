# Step 06 — Linux accounts. SOURCED.
#   administrator (ADMIN_USER, default dentalos-admin): sudo, individual SSH key, console password typed by the
#     technician (hidden input, never in argv/logs) for the local emergency access;
#   technicians (TECH_USERS = user:role:/key.pub): role admin = sudo; role tech = no sudo except the read-only
#     diagnostic (/etc/sudoers.d/dentalos-server-setup);
#   application accounts (app_account_setup, from the registry): no sudo, no docker/adm/lxd group, password
#     locked, home 700, unique UID, unique subordinate ranges, linger, systemd limits.
# No universal password, no key shared between servers or clients: every key is given per server and per person.

# shellcheck shell=bash
step_06_title() { echo "Création des comptes Linux"; }
DSS_TECH_GROUP=dss-tech

# dss_check_pubkey <file>: one public key line on stdout, or die.
dss_check_pubkey() {
  local f=$1 k
  [ -f "$f" ] || die "clé publique introuvable : $f"
  grep -q 'PRIVATE KEY' "$f" && die "$f contient une clé PRIVÉE : refusé (seule la clé publique .pub est acceptée)"
  k=$(grep -vE '^\s*(#|$)' "$f" | head -n 1 | tr -d '\r')
  [[ "$k" =~ ^(ssh-ed25519|sk-ssh-ed25519@openssh.com|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ssh-rsa)\ [A-Za-z0-9+/=]+(\ [^[:cntrl:]]*)?$ ]] || die "$f : clé publique OpenSSH attendue"
  if [[ "$k" == ssh-rsa* ]]; then
    local bits; bits=$(printf '%s\n' "$k" | ssh-keygen -lf - 2>/dev/null | awk '{ print $1 }')
    [ "${bits:-0}" -ge 3072 ] || die "$f : clé RSA de ${bits:-?} bits (3072 au minimum ; ed25519 conseillée)"
  fi
  printf '%s\n' "$k" | ssh-keygen -lf - >/dev/null 2>&1 || die "$f : clé illisible (ssh-keygen)"
  printf '%s' "$k"
}

# dss_install_key <user> <key-line> <options>: appended once (by key material), file 600.
dss_install_key() {
  local u=$1 key=$2 opts=$3 home f material
  home=$(dss_user_home "$u"); [ -n "$home" ] || home=/home/$u   # simulation: account not created yet
  f="$home/.ssh/authorized_keys"
  material=$(printf '%s' "$key" | awk '{ print $2 }')
  dss_mkdir "$home/.ssh" 700 "$u:$u"
  if grep -qsF "$material" "$(dss_path "$f")"; then printf '  = clé déjà autorisée pour %s\n' "$u"; return 0; fi
  if [ "$DSS_DRY_RUN" = 1 ]; then act "autoriser la clé $(printf '%s\n' "$key" | ssh-keygen -lf - 2>/dev/null | awk '{ print $2 }') pour $u" true; return 0; fi
  printf '%s%s\n' "${opts:+$opts }" "$key" >> "$(dss_path "$f")"
  chown "$u:$u" "$(dss_path "$f")"; chmod 600 "$(dss_path "$f")"
  say "clé $(printf '%s\n' "$key" | ssh-keygen -lf - 2>/dev/null | awk '{ print $2 }') autorisée pour $u"
}

dss_set_console_password() { # <user> — hidden input, through chpasswd's stdin (never argv)
  local u=$1 p1 p2
  [ "$DSS_DRY_RUN" = 1 ] && { act "définir le mot de passe de console de $u (saisie protégée)" true; return 0; }
  if [ "$DSS_NONINTERACTIVE" = 1 ] || [ ! -t 0 ]; then warn "mot de passe de console de $u non défini (mode non interactif) : accès de secours local à prévoir"; return 0; fi
  while :; do
    dss_ask_secret p1 "Mot de passe de CONSOLE pour $u (secours local, 12 caractères min.)"
    [ "${#p1}" -ge 12 ] || { echo "trop court"; continue; }
    dss_ask_secret p2 "Confirmer"
    [ "$p1" = "$p2" ] && break; echo "différents, recommencer"
  done
  printf '%s:%s\n' "$u" "$p1" | chpasswd
  p1=""; p2=""
  say "mot de passe de console de $u défini (jamais journalisé ; à remettre au propriétaire sous pli)"
}

step_06_apply() {
  local a=$CFG_ADMIN_USER key
  # Administrator.
  if dss_user_exists "$a"; then say "administrateur $a : existe déjà (conservé)"
  else act "créer l'administrateur $a" useradd --create-home --shell /bin/bash --comment "DentalOS Server administrator" "$a"; fi
  id -nG "$a" 2>/dev/null | grep -qw sudo || act "$a dans le groupe sudo" usermod -aG sudo "$a"
  if [ -n "$CFG_ADMIN_PUBKEY_FILE" ]; then key=$(dss_check_pubkey "$CFG_ADMIN_PUBKEY_FILE") || die "ADMIN_PUBKEY_FILE refusée"; dss_install_key "$a" "$key" "no-agent-forwarding,no-X11-forwarding"
  else warn "ADMIN_PUBKEY_FILE vide : aucune clé ajoutée pour $a (l'étape 08 refusera de désactiver les mots de passe)"; fi
  case "$CFG_ADMIN_SET_PASSWORD" in
    ask) if [ "$(passwd -S "$a" 2>/dev/null | awk '{ print $2 }')" = P ]; then say "$a a déjà un mot de passe de console (conservé)"; else dss_set_console_password "$a"; fi ;;
    keep | 0) : ;;
  esac
  local ah; ah=$(dss_user_home "$a"); dss_mkdir "${ah:-/home/$a}" 750 -

  # Technicians.
  local entry u role kf
  for entry in ${CFG_TECH_USERS//,/ }; do
    IFS=: read -r u role kf <<< "$entry"
    key=$(dss_check_pubkey "$kf") || die "TECH_USERS : clé de $u refusée"
    dss_user_exists "$u" || act "créer le compte technicien $u ($role)" useradd --create-home --shell /bin/bash --comment "Technician ($role)" "$u"
    [ "$(passwd -S "$u" 2>/dev/null | awk '{ print $2 }')" = P ] || act "verrouiller le mot de passe de $u (clé seulement)" passwd -l "$u"
    if [ "$role" = admin ]; then id -nG "$u" | grep -qw sudo || act "$u dans le groupe sudo" usermod -aG sudo "$u"
    else
      getent group "$DSS_TECH_GROUP" >/dev/null || act "créer le groupe $DSS_TECH_GROUP" groupadd --system "$DSS_TECH_GROUP"
      id -nG "$u" 2>/dev/null | grep -qw "$DSS_TECH_GROUP" || act "$u dans le groupe $DSS_TECH_GROUP" usermod -aG "$DSS_TECH_GROUP" "$u"
    fi
    dss_install_key "$u" "$key" "no-agent-forwarding,no-X11-forwarding"
  done
  # Read-only diagnostic for the tech role (exact commands, no argument wildcard).
  write_file /etc/sudoers.d/dentalos-server-setup 440 - <<EOF
$DSS_MARK (step 06): technicians (group $DSS_TECH_GROUP) may run the READ-ONLY diagnostic only.
%$DSS_TECH_GROUP ALL=(root) NOPASSWD: /usr/local/sbin/dentalos-server-check, /usr/local/sbin/dentalos-server-check --json, /usr/local/sbin/dentalos-server-setup audit, /usr/local/sbin/dentalos-server-setup app list
EOF
  [ "$DSS_DRY_RUN" = 1 ] || visudo -cf "$(dss_path /etc/sudoers.d/dentalos-server-setup)" >/dev/null || { rm -f "$(dss_path /etc/sudoers.d/dentalos-server-setup)"; die "règle sudoers invalide : retirée"; }

  # Application environments listed in the configuration (APPS): prepared from /etc/dentalos-server/apps.d/<id>.conf.
  local app
  for app in ${CFG_APPS//,/ }; do
    local def; def=$(dss_path "$DSS_ETC/apps.d/$app.conf")
    [ -f "$def" ] || [ -f "$DSS_CONFIG_DIR/apps.d/$app.conf" ] || die "APPS=$app : définition $DSS_ETC/apps.d/$app.conf (ou à côté de la configuration) introuvable"
    [ -f "$def" ] || def="$DSS_CONFIG_DIR/apps.d/$app.conf"
    app_prepare "$def"
  done
}

# ---- Application account ----------------------------------------------------------------------------------------
app_account_setup() { # registry in R_* (UID filled in here)
  local u=$R_APP_USER
  if dss_user_exists "$u"; then say "compte $u : existe déjà (réservé par le registre)"
  else act "créer le compte applicatif $u" useradd --create-home --shell /bin/bash --comment "Application $R_APP_ID (DentalOS Server Setup)" "$u"
    act "verrouiller son mot de passe (clé SSH uniquement)" passwd -l "$u"; fi
  if [ "$DSS_DRY_RUN" = 1 ] && ! dss_user_exists "$u"; then R_UID="<uid>"; R_GID="<gid>"; R_HOME="/home/$u"
  else R_UID=$(id -u "$u"); R_GID=$(id -g "$u"); R_HOME=$(dss_user_home "$u"); fi
  R_DOCKER_SOCK="/run/user/$R_UID/docker.sock"
  local g; for g in $(id -Gn "$u" 2>/dev/null); do case "$g" in docker | sudo | adm | lxd | wheel) die "$u appartient au groupe $g : refusé (à retirer après examen)" ;; esac; done
  dss_mkdir "$R_HOME" 700 "$u:$u"

  local kind start
  for kind in uid gid; do
    local cur; cur=$(awk -F: -v u="$u" '$1 == u { print $2; exit }' "$(dss_path "/etc/sub$kind")" 2>/dev/null)
    if [ -n "$cur" ]; then printf -v "R_SUB${kind^^}_START" '%s' "$cur"; say "sub$kind de $u : $cur (conservé)"
    else
      start=${DSS_SUB_START:-$(dss_next_sub_start)}; DSS_SUB_START=$start
      act "sub$kind $start-$((start + DSS_SUB_SIZE - 1)) pour $u (après toutes les plages existantes)" usermod "--add-sub${kind}s" "$start-$((start + DSS_SUB_SIZE - 1))" "$u"
      printf -v "R_SUB${kind^^}_START" '%s' "$start"
    fi
  done
  unset DSS_SUB_START
  R_SUBUID_COUNT=$DSS_SUB_SIZE; R_SUBGID_COUNT=$DSS_SUB_SIZE

  dss_linger "$u" || act "activer linger pour $u (services sans session ouverte)" loginctl enable-linger "$u"
  if [ -n "${APP_SSH_PUBKEY_FILE:-}" ]; then
    local key opts="no-agent-forwarding,no-X11-forwarding"
    key=$(dss_check_pubkey "$APP_SSH_PUBKEY_FILE") || die "SSH_PUBKEY_FILE de $R_APP_ID refusée"
    [ -z "${APP_SSH_FROM:-}" ] || opts="from=\"$APP_SSH_FROM\",$opts"
    dss_install_key "$u" "$key" "$opts"
  fi

  # systemd limits of every process of the account (its rootless daemon included). A drop-in written by
  # the DentalOS Local installer (50-dentalos.conf) is kept as it is.
  local d="/etc/systemd/system/user-$R_UID.slice.d"
  if [ -f "$(dss_path "$d/50-dentalos.conf")" ]; then say "plafonds de $u posés par l'installateur DentalOS Local (50-dentalos.conf) : conservés"
  else
    write_file "$d/50-dentalos-server-setup.conf" 644 - <<EOF
$DSS_MARK (step 06): limits of application $R_APP_ID (account $u).
[Slice]
MemoryMax=$R_MEMORY_MAX
CPUQuota=$R_CPU_QUOTA
TasksMax=$R_TASKS_MAX
EOF
    act "recharger systemd" systemctl daemon-reload
  fi
}

app_account_check() { # registry in R_*
  local u=$R_APP_USER id_now
  if ! dss_user_exists "$u"; then chk 06 "$R_APP_ID:account" block FAIL "compte $u absent"; return; fi
  id_now=$(id -u "$u")
  [ "$id_now" = "$R_UID" ] && chk 06 "$R_APP_ID:account" block OK "$u (uid $R_UID, gid $R_GID)" || chk 06 "$R_APP_ID:account" block FAIL "$u : uid $id_now ≠ registre $R_UID"
  local m; m=$(stat -c %a "$(dss_path "$R_HOME")" 2>/dev/null)
  [ "$m" = 700 ] || [ "$m" = 750 ] && chk 06 "$R_APP_ID:home" block OK "$R_HOME ($m)" || chk 06 "$R_APP_ID:home" block FAIL "$R_HOME en mode ${m:-?} (700 attendu)"
  local ps; ps=$(passwd -S "$u" 2>/dev/null | awk '{ print $2 }')
  [ "$ps" = L ] || [ "$ps" = NP ] && chk 06 "$R_APP_ID:password" block OK "mot de passe verrouillé" || chk 06 "$R_APP_ID:password" block FAIL "$u a un mot de passe utilisable"
  sudo -l -U "$u" 2>/dev/null | grep -qE '\(ALL( : ALL)?\) ' && chk 06 "$R_APP_ID:sudo" block FAIL "$u a des droits sudo" || chk 06 "$R_APP_ID:sudo" block OK "aucun droit sudo"
  dss_linger "$u" && chk 06 "$R_APP_ID:linger" block OK "linger activé" || chk 06 "$R_APP_ID:linger" block FAIL "linger désactivé"
  grep -q "^$u:$R_SUBUID_START:" "$(dss_path /etc/subuid)" && grep -q "^$u:$R_SUBGID_START:" "$(dss_path /etc/subgid)" \
    && chk 06 "$R_APP_ID:subids" block OK "subuid $R_SUBUID_START, subgid $R_SUBGID_START (+$R_SUBUID_COUNT)" \
    || chk 06 "$R_APP_ID:subids" block FAIL "plages subuid/subgid différentes du registre"
  local slice; slice=$(systemctl show "user-$R_UID.slice" -p MemoryMax -p CPUQuotaPerSecUSec 2>/dev/null | tr '\n' ' ')
  case "$slice" in *MemoryMax=infinity*) chk 06 "$R_APP_ID:limits" reco WARN "aucun plafond mémoire effectif sur user-$R_UID.slice" ;;
    *MemoryMax=*) chk 06 "$R_APP_ID:limits" reco OK "plafonds effectifs : $slice" ;; *) chk 06 "$R_APP_ID:limits" reco WARN "plafonds non lus" ;; esac
}

step_06_check() {
  local a=$CFG_ADMIN_USER h f n
  if dss_user_exists "$a"; then
    id -nG "$a" | grep -qw sudo && chk 06 admin-account block OK "$a (sudo)" || chk 06 admin-account block FAIL "$a sans sudo"
    h=$(dss_user_home "$a"); f=$(dss_path "$h/.ssh/authorized_keys")
    n=$(grep -cE '(ssh-ed25519|sk-ssh-ed25519|ecdsa-sha2|ssh-rsa) ' "$f" 2>/dev/null || true)
    [ "${n:-0}" -ge 1 ] && chk 06 admin-key reco OK "$n clé(s) SSH individuelle(s) pour $a" || chk 06 admin-key reco FAIL "aucune clé SSH pour $a (administration par mot de passe : réserve)"
    case "$(passwd -S "$a" 2>/dev/null | awk '{ print $2 }')" in P) chk 06 admin-console reco OK "mot de passe de console défini (secours local)" ;;
      *) chk 06 admin-console reco WARN "pas de mot de passe de console pour $a : accès de secours local impossible" ;; esac
  else chk 06 admin-account block FAIL "administrateur $a absent"; fi
  # One key must never be shared by two accounts of this server (no common key).
  local dup; dup=$(for h in $(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 { print $6 }'); do
      grep -hoE '(ssh-ed25519|sk-ssh-ed25519@openssh.com|ecdsa-sha2-nistp[0-9]+|ssh-rsa) [A-Za-z0-9+/=]+' "$(dss_path "$h/.ssh/authorized_keys")" 2>/dev/null | sort -u
    done | sort | uniq -d | wc -l)
  [ "$dup" = 0 ] && chk 06 shared-keys reco OK "aucune clé partagée entre comptes" || chk 06 shared-keys reco WARN "$dup clé(s) autorisée(s) sur plusieurs comptes (une clé par personne et par usage)"
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_account_check; done
  [ -n "$(dss_path /root/.ssh/authorized_keys)" ] && [ -s "$(dss_path /root/.ssh/authorized_keys)" ] && chk 06 root-keys reco WARN "root a des clés autorisées (connexion root interdite à l'étape 08)"
  return 0
}
