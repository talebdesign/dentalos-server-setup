# Step 08 — SSH hardening. SOURCED. Generalises deploy/server/11-ssh-hardening.sh of DentalOS Local.
#
# Drop-in /etc/ssh/sshd_config.d/00-dentalos-server-setup.conf (read before 50-cloud-init.conf; sshd keeps the
# FIRST value it reads). Keys only, no root login, LogLevel VERBOSE (key fingerprint of every login in the
# journal), bounded attempts, revoked keys file. Never AllowUsers (it would lock out the accounts of other
# applications); AllowGroups only on request (SSH_ALLOW_GROUPS=1) and only if every account holding a key is in
# an allowed group.
#
# Lock-out protection (never lock the technician out):
#   1. password authentication is disabled ONLY when every sudo-capable account that will be allowed has a
#      readable key with correct permissions (StrictModes), and the effective configuration (sshd -T -C) lets
#      the administrator in by key;
#   2. sshd -t before any reload; reload (never restart: open sessions stay up);
#   3. automatic rollback 10 minutes later unless `dentalos-server-setup ssh confirm` is run after a NEW
#      connection has been tested; `ssh rollback` removes the drop-in at once;
#   4. local console + administrator password (step 06) = emergency access.

# shellcheck shell=bash
step_08_title() { echo "Sécurisation SSH"; }
DSS_SSH_DROPIN=/etc/ssh/sshd_config.d/00-dentalos-server-setup.conf
DSS_SSH_REVOKED=/etc/ssh/dentalos-revoked-keys
DSS_SSH_GROUP=dss-ssh
DSS_SSH_UNIT=dentalos-ssh-rollback

# Ubuntu 24.04 starts sshd on demand (ssh.socket): before the first connection /run/sshd does not exist and
# `sshd -t` / `sshd -T` fail (« Missing privilege separation directory »). Create it as ssh.service would
# (RuntimeDirectory=sshd, 755) — a runtime directory only, nothing configured. Found by the Autoinstall VM test.
dss_sshd() { [ -d "$(dss_path /run/sshd)" ] || mkdir -p -m 755 "$(dss_path /run/sshd)" 2>/dev/null; sshd "$@"; }
dss_reload_ssh() { if systemctl is-active --quiet ssh.service; then systemctl reload ssh.service; fi; }

# dss_key_ok <user>: 0 when the account has at least one parsable key and StrictModes-compatible permissions.
dss_key_ok() {
  local u=$1 h f x
  h=$(dss_user_home "$u"); f="$h/.ssh/authorized_keys"
  grep -qE '^[^#]*(ssh-ed25519|sk-ssh-ed25519|ecdsa-sha2|ssh-rsa) ' "$(dss_path "$f")" 2>/dev/null || return 1
  ssh-keygen -lf "$(dss_path "$f")" >/dev/null 2>&1 || return 1
  for x in "$h" "$h/.ssh" "$f"; do
    [ "$(stat -c %U "$(dss_path "$x")")" = "$u" ] || return 1
    [ $(( 0$(stat -c %a "$(dss_path "$x")") & 022 )) -eq 0 ] || return 1
  done
}

dss_ssh_admins() { # accounts that can administer the server (sudo group members + configured admins)
  { getent group sudo | cut -d: -f4 | tr ',' '\n'; echo "$CFG_ADMIN_USER"; } | grep -v '^$' | sort -u
}

dss_ssh_dropin_content() {
  local allow=""
  [ "$CFG_SSH_ALLOW_GROUPS" = 1 ] && allow="AllowGroups $DSS_SSH_GROUP"
  printf '%s (step 08). Remove this file (or: dentalos-server-setup ssh rollback) to go back.\n' "$DSS_MARK"
  [ "$CFG_SSH_DISABLE_PASSWORD" != 1 ] || printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n'
  cat <<EOF
PubkeyAuthentication yes
PermitRootLogin no
PermitEmptyPasswords no
X11Forwarding no
MaxAuthTries 4
MaxSessions 6
LoginGraceTime 30
ClientAliveInterval 300
ClientAliveCountMax 2
LogLevel VERBOSE
RevokedKeys $DSS_SSH_REVOKED
${allow}
EOF
}

step_08_apply() {
  dss_pkg_installed openssh-server || die "openssh-server absent (Ubuntu Server l'installe par défaut)"
  dss_fail2ban_apply
  # Pre-conditions: never lock the technician out.
  local u bad=""
  if [ "$DSS_DRY_RUN" = 1 ] && ! dss_user_exists "$CFG_ADMIN_USER"; then
    say "[simulation] $CFG_ADMIN_USER sera créé à l'étape 06 : clé et permissions vérifiées à l'exécution réelle"
  elif [ "$CFG_SSH_DISABLE_PASSWORD" = 1 ]; then
    dss_key_ok "$CFG_ADMIN_USER" || die "$CFG_ADMIN_USER n'a pas de clé SSH valide (ou permissions incorrectes) : mots de passe NON désactivés"
    for u in $(dss_ssh_admins); do dss_user_exists "$u" && ! dss_key_ok "$u" && bad+=" $u"; done
    [ -z "$bad" ] || warn "comptes sudo sans clé valide :$bad — ils ne pourront plus se connecter en SSH (console uniquement)"
  fi
  if [ "$CFG_SSH_ALLOW_GROUPS" = 1 ]; then
    getent group "$DSS_SSH_GROUP" >/dev/null || act "créer le groupe $DSS_SSH_GROUP" groupadd --system "$DSS_SSH_GROUP"
    local h; for u in $(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 { print $1 }'); do
      h=$(dss_user_home "$u"); [ -s "$(dss_path "$h/.ssh/authorized_keys")" ] || continue
      id -nG "$u" | grep -qw "$DSS_SSH_GROUP" || act "$u dans $DSS_SSH_GROUP (il a une clé : ne pas l'exclure)" usermod -aG "$DSS_SSH_GROUP" "$u"
    done
  fi
  [ -f "$(dss_path "$DSS_SSH_REVOKED")" ] || printf '%s (step 08): revoked public keys, one per line (refused for every account).\n' "$DSS_MARK" | write_file "$DSS_SSH_REVOKED" 644 -
  if [ -f "$(dss_path /etc/ssh/sshd_config.d/00-dentalos-hardening.conf)" ]; then
    warn "00-dentalos-hardening.conf (scripts historiques) présent : il est lu AVANT ce fichier et l'emporte ; conservé"
  fi

  local new; new=$(dss_ssh_dropin_content)
  if [ -f "$(dss_path "$DSS_SSH_DROPIN")" ] && [ "$(cat "$(dss_path "$DSS_SSH_DROPIN")")" = "$new" ]; then
    say "configuration SSH déjà en place"; return 0
  fi
  printf '%s\n' "$new" | write_file "$DSS_SSH_DROPIN" 644 - || die "$DSS_SSH_DROPIN existe sans la marque de Server Setup : non modifié, à examiner"
  [ "$DSS_DRY_RUN" = 1 ] && { act "sshd -t, rechargement, retour arrière automatique dans 10 min" true; return 0; }
  if ! dss_sshd -t 2>/dev/null; then rm -f "$(dss_path "$DSS_SSH_DROPIN")"; die "sshd -t refuse la configuration : fichier retiré, rien n'a changé"; fi
  # The administrator must still get in by key under the effective configuration.
  local eff; eff=$(dss_sshd -T -C "user=$CFG_ADMIN_USER,host=localhost,addr=127.0.0.1" 2>/dev/null)
  printf '%s\n' "$eff" | grep -q '^pubkeyauthentication yes' || { rm -f "$(dss_path "$DSS_SSH_DROPIN")"; die "l'administrateur ne pourrait pas se connecter par clé : fichier retiré"; }
  if [ "$CFG_SSH_ALLOW_GROUPS" = 1 ] && ! id -nG "$CFG_ADMIN_USER" | grep -qw "$DSS_SSH_GROUP"; then
    rm -f "$(dss_path "$DSS_SSH_DROPIN")"; die "$CFG_ADMIN_USER hors du groupe $DSS_SSH_GROUP : fichier retiré"
  fi
  if [ "$CFG_SSH_AUTO_CONFIRM" = 1 ]; then
    # Unattended first boot (Autoinstall): no open session to lose, the console is the emergency access. The
    # configuration has been validated above (sshd -t, admin key, effective pubkey access): no timer.
    dss_reload_ssh; dss_state_set ssh_confirm done
    say "SSH durci, confirmé automatiquement (SSH_AUTO_CONFIRM=1 : validation sshd -t + accès par clé de $CFG_ADMIN_USER)"
    return 0
  fi
  systemctl stop "$DSS_SSH_UNIT.timer" 2>/dev/null || true
  systemctl reset-failed "$DSS_SSH_UNIT.timer" "$DSS_SSH_UNIT.service" 2>/dev/null || true
  systemd-run --quiet --unit="$DSS_SSH_UNIT" --on-active=10min /bin/sh -c "rm -f $DSS_SSH_DROPIN && mkdir -p -m 755 /run/sshd && sshd -t && { ! systemctl is-active --quiet ssh.service || systemctl reload ssh.service; }"
  dss_reload_ssh
  dss_state_set ssh_confirm pending
  cat <<EOF

  SSH durci. RETOUR ARRIÈRE AUTOMATIQUE dans 10 minutes sauf confirmation.
  Garder CETTE session ouverte. Depuis le poste du technicien, ouvrir une NOUVELLE connexion :
     ssh -i <clé> $CFG_ADMIN_USER@<adresse du serveur>        (doit réussir)
     ssh -o PubkeyAuthentication=no $CFG_ADMIN_USER@<adresse>  (doit être REFUSÉE)
  Puis : sudo dentalos-server-setup ssh confirm
EOF
}

dss_ssh_confirm() {
  [ -f "$(dss_path "$DSS_SSH_DROPIN")" ] || { dss_state_set ssh_confirm rolled-back; die "durcissement SSH absent (retour arrière automatique déjà fait ?) : rien à confirmer — relancer l'étape 08"; }
  systemctl stop "$DSS_SSH_UNIT.timer" 2>/dev/null && say "retour arrière automatique SSH annulé" || say "aucun retour arrière SSH en attente"
  dss_state_set ssh_confirm done
}
dss_ssh_rollback() {
  [ -f "$(dss_path "$DSS_SSH_DROPIN")" ] && act "retirer $DSS_SSH_DROPIN" rm -f "$(dss_path "$DSS_SSH_DROPIN")"
  dss_sshd -t && dss_reload_ssh
  systemctl stop "$DSS_SSH_UNIT.timer" 2>/dev/null || true
  dss_state_set ssh_confirm rolled-back
  say "SSH : configuration précédente rétablie"
}

# Revocation: the key goes to RevokedKeys (refused for EVERY account at once) and is removed from the
# authorized_keys files that hold it (copies kept in /var/lib/dentalos-server/backups/).
dss_ssh_revoke() { # <public key file | SHA256:fingerprint>
  local arg=$1 fpr material h f
  if [ -f "$arg" ]; then material=$(dss_check_pubkey "$arg") || die "clé refusée : $arg"; fpr=$(printf '%s\n' "$material" | ssh-keygen -lf - | awk '{ print $2 }')
  else fpr=$arg; [[ "$fpr" =~ ^SHA256:[A-Za-z0-9+/]{43}$ ]] || usage_die "empreinte SHA256:… ou fichier .pub attendu"; fi
  # Never lock the administrator out: with password logins refused, keep at least one OTHER valid key for him.
  local ah af left
  ah=$(dss_user_home "$CFG_ADMIN_USER"); af=$(dss_path "$ah/.ssh/authorized_keys")
  if [ -f "$af" ] && dss_sshd -T 2>/dev/null | grep -q '^passwordauthentication no'; then
    left=$(ssh-keygen -lf "$af" 2>/dev/null | awk -v f="$fpr" '$2 != f' | wc -l)
    if [ "$left" -eq 0 ]; then
      dss_confirm_typed "REVOQUER" "C'est la DERNIÈRE clé de $CFG_ADMIN_USER et les mots de passe SSH sont refusés : il ne pourra plus se connecter qu'à la console." \
        || die "révocation annulée : ajouter d'abord une autre clé à $CFG_ADMIN_USER"
    fi
  fi
  local found=0
  for h in $(getent passwd | awk -F: '$3 == 0 || ($3 >= 1000 && $3 < 60000) { print $6 }'); do
    f=$(dss_path "$h/.ssh/authorized_keys"); [ -f "$f" ] || continue
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      if [ "$(printf '%s\n' "$line" | ssh-keygen -lf - 2>/dev/null | awk '{ print $2 }')" = "$fpr" ]; then
        found=1; [ -n "$material" ] || material=$(printf '%s\n' "$line" | grep -oE '(ssh-ed25519|sk-ssh-ed25519@openssh.com|ecdsa-sha2-nistp[0-9]+|ssh-rsa) [A-Za-z0-9+/=]+')
        dss_backup_file "$h/.ssh/authorized_keys"
        act "retirer la clé $fpr de $h/.ssh/authorized_keys" sed -i "\#$(printf '%s' "$line" | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^AAAA/) print $i }')#d" "$f"
      fi
    done < "$f"
  done
  [ -n "${material:-}" ] || die "clé $fpr introuvable sur ce serveur ; fournir le fichier .pub pour la révoquer quand même"
  grep -qF "$(printf '%s' "$material" | awk '{ print $2 }')" "$(dss_path "$DSS_SSH_REVOKED")" 2>/dev/null || {
    [ "$DSS_DRY_RUN" = 1 ] || printf '%s\n' "$material" >> "$(dss_path "$DSS_SSH_REVOKED")"; }
  say "clé $fpr révoquée ($([ $found = 1 ] && echo 'retirée des comptes et ' )ajoutée à $DSS_SSH_REVOKED)"
}

dss_ssh_list() {
  local h u f
  printf '%-20s %-52s %s\n' COMPTE EMPREINTE COMMENTAIRE
  while IFS=: read -r u _ uid _ _ h _; do
    [ "$uid" = 0 ] || { [ "$uid" -ge 1000 ] && [ "$uid" -lt 60000 ]; } || continue
    f=$(dss_path "$h/.ssh/authorized_keys"); [ -f "$f" ] || continue
    ssh-keygen -lf "$f" 2>/dev/null | awk -v u="$u" '{ c = ""; for (i = 3; i < NF; i++) c = c $i " "; printf "%-20s %-52s %s\n", u, $2, c }'
  done < <(getent passwd)
}

step_08_check() {
  local eff; eff=$(dss_sshd -T -C "user=$CFG_ADMIN_USER,host=localhost,addr=127.0.0.1" 2>/dev/null)
  if [ -z "$eff" ]; then chk 08 sshd-config block FAIL "sshd -T illisible (configuration invalide ?)"; return; fi
  printf '%s\n' "$eff" | grep -q '^permitrootlogin no' && chk 08 root-login block OK "connexion root interdite" || chk 08 root-login block FAIL "connexion root possible ($(printf '%s\n' "$eff" | grep '^permitrootlogin'))"
  if printf '%s\n' "$eff" | grep -q '^passwordauthentication no'; then chk 08 password-auth reco OK "mots de passe refusés en SSH (clés uniquement)"
  else chk 08 password-auth reco WARN "authentification SSH par mot de passe active"; fi
  printf '%s\n' "$eff" | grep -q '^pubkeyauthentication yes' && chk 08 pubkey-auth block OK "authentification par clé" || chk 08 pubkey-auth block FAIL "clés refusées"
  printf '%s\n' "$eff" | grep -qi '^loglevel verbose' && chk 08 ssh-logging reco OK "journal des connexions avec empreinte de clé (LogLevel VERBOSE)" || chk 08 ssh-logging reco WARN "LogLevel sans empreinte de clé"
  local mat; mat=$(printf '%s\n' "$eff" | awk '$1 == "maxauthtries" { print $2 }')
  [ "${mat:-6}" -le 4 ] && chk 08 max-auth reco OK "MaxAuthTries $mat" || chk 08 max-auth reco WARN "MaxAuthTries ${mat:-?}"
  if dss_key_ok "$CFG_ADMIN_USER"; then chk 08 admin-key-usable block OK "$CFG_ADMIN_USER : clé valide, permissions StrictModes"
  elif printf '%s\n' "$eff" | grep -q '^passwordauthentication no'; then chk 08 admin-key-usable block FAIL "$CFG_ADMIN_USER sans clé utilisable ET mots de passe refusés : administrateur bloqué hors SSH"
  else chk 08 admin-key-usable reco WARN "$CFG_ADMIN_USER sans clé : accès SSH par mot de passe seulement (réserve)"; fi
  case "$(dss_state_get ssh_confirm)" in
    pending) if systemctl is-active --quiet "$DSS_SSH_UNIT.timer" 2>/dev/null; then chk 08 ssh-confirm reco WARN "durcissement SSH NON confirmé : retour arrière automatique armé (ssh confirm)"
             else chk 08 ssh-confirm reco WARN "durcissement non confirmé et minuteur expiré : configuration revenue en arrière"; fi ;;
  esac
  if [ "$CFG_FAIL2BAN" = 1 ]; then
    if systemctl is-active --quiet fail2ban 2>/dev/null && fail2ban-client status sshd >/dev/null 2>&1; then chk 08 fail2ban reco OK "fail2ban : prison sshd active"
    else chk 08 fail2ban reco WARN "fail2ban : prison sshd inactive"; fi
  fi
}

# fail2ban jail (part of step 08: protection against repeated attempts).
dss_fail2ban_apply() {
  [ "$CFG_FAIL2BAN" = 1 ] || return 0
  write_file /etc/fail2ban/jail.d/dentalos-server-setup.conf 644 - <<EOF
$DSS_MARK (step 08): repeated SSH failures banned for 1 h (loopback never banned; console always works).
[sshd]
enabled = true
backend = systemd
port = $CFG_SSH_PORT
maxretry = 5
findtime = 10m
bantime = 1h
ignoreip = 127.0.0.1/8 ::1
EOF
  act "activer fail2ban" systemctl enable fail2ban.service
  [ "$DSS_DRY_RUN" = 1 ] || systemctl reload-or-restart fail2ban.service
}
