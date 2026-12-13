# DentalOS Server Setup — interactive terminal interface (main path of V1). SOURCED by bin/dentalos-server-setup.
#
# A thin layer over the existing commands: every action runs the same functions as the CLI, in a SUBSHELL (a
# refusal or a failure returns to the menu instead of leaving it), changes are summarised and confirmed first,
# every question can be cancelled (empty answer or « q »). Works on the console or over SSH (plain text, no
# dialog library). Secrets are typed hidden (dss_ask_secret) and never written.

# shellcheck shell=bash
DSS_CONF=/etc/dentalos-server/server.conf

# ---- small UI helpers --------------------------------------------------------------------------------------
ui_pause() { [ -t 0 ] || return 0; read -r -p "Entrée pour revenir au menu…" _; }
# ui_ask <var> <question> [default]: empty answer = default; « q » = cancel (returns 1).
ui_ask() {
  local __v=$1 q=$2 d=${3:-} a
  read -r -p "$q${d:+ [$d]} : " a || return 1
  case "$a" in q | Q) return 1 ;; '') a=$d ;; esac
  dss_safe_value "$a" || { echo "caractères interdits (\$ \` \" ' \\ ; | & < >)"; return 1; }
  printf -v "$__v" '%s' "$a"
}
# ui_yes <question> [default o|n]: an empty answer takes the default (n when not given).
ui_yes() {
  local a d=${2:-n}
  read -r -p "$1 $([ "$d" = o ] && echo '[O/n]' || echo '[o/N]') : " a || return 1
  [ -n "$a" ] || a=$d
  case "$a" in o | O | oui | y | Y) return 0 ;; *) return 1 ;; esac
}
ui_title() { printf '\n%s%s%s\n%s\n' "$C_B" "$1" "$C_0" "$(printf '%*s' "${#1}" '' | tr ' ' '-')"; }
ui_run() { # <label> <command…> : runs in a subshell, reports the exit code in words
  local rc; ( "${@:2}" ); rc=$?
  case "$rc" in 0) printf '\n%s%s : terminé.%s\n' "$C_OK" "$1" "$C_0" ;;
    10) printf '\n%s%s : terminé avec avertissements.%s\n' "$C_WARN" "$1" "$C_0" ;;
    3) printf '\n%s%s : NOT READY (prérequis bloquants).%s\n' "$C_FAIL" "$1" "$C_0" ;;
    4) printf '\n%s%s : action humaine requise (confirmation SSH / pare-feu).%s\n' "$C_WARN" "$1" "$C_0" ;;
    5) printf '\n%s%s : une autre exécution est en cours.%s\n' "$C_WARN" "$1" "$C_0" ;;
    *) printf '\n%s%s : échec (code %s) — journal %s/setup.log%s\n' "$C_FAIL" "$1" "$rc" "$DSS_LOGDIR" "$C_0" ;; esac
  return "$rc"
}

# Public key: a file path, or the key pasted on one line. A pasted key is only STAGED: it is written to
# /etc/dentalos-server/keys/<name>.pub (644) by ui_keys_commit once the wizard is confirmed, never before.
UI_PENDING_KEYS=()
ui_pubkey() { # <var> <name> <question>
  local __v=$1 name=$2 a f tmp
  read -r -p "$3 (chemin d'un fichier .pub, OU coller la clé publique ; vide = aucune) : " a || return 1
  [ -n "$a" ] || { printf -v "$__v" '%s' ""; return 0; }
  if [ -f "$a" ]; then
    ( dss_check_pubkey "$a" >/dev/null ) || { echo "clé refusée"; return 1; }
    f=$(realpath "$a"); tmp=$f
  else
    dss_valid_user "$name" || { echo "nom de compte invalide : $name"; return 1; }
    tmp=$(mktemp); printf '%s\n' "$a" > "$tmp"
    ( dss_check_pubkey "$tmp" >/dev/null ) || { rm -f "$tmp"; echo "clé publique OpenSSH invalide (ou clé privée) : refusée"; return 1; }
    f=/etc/dentalos-server/keys/$name.pub
    UI_PENDING_KEYS+=("$tmp|$f")
  fi
  echo "  clé : $(ssh-keygen -lf "$tmp" 2>/dev/null | awk '{ print $2, $3 }')"
  printf -v "$__v" '%s' "$f"
}
ui_keys_commit() { local p; for p in "${UI_PENDING_KEYS[@]}"; do
  install -d -m 755 "$(dss_path /etc/dentalos-server/keys)"
  [ ! -f "$(dss_path "${p#*|}")" ] || cp -p "$(dss_path "${p#*|}")" "$(dss_path "${p#*|}").$(dss_stamp).bak"
  install -m 644 "${p%%|*}" "$(dss_path "${p#*|}")"; rm -f "${p%%|*}"; done; UI_PENDING_KEYS=(); }
ui_keys_drop() { local p; for p in "${UI_PENDING_KEYS[@]}"; do rm -f "${p%%|*}"; done; UI_PENDING_KEYS=(); }

# Actions run by the menu (each in a subshell through ui_run: functions are inherited, a refusal returns here).
m_check() { load_config; dss_server_check; }
m_app_add() { load_config; dss_lock; dss_log_open "app add (menu)"; app_prepare "$1"; }
m_app_verify() { load_config; app_verify "$1" --selftest; }
m_ssh_confirm() { load_config; dss_ssh_confirm; }
m_ssh_rollback() { load_config; dss_ssh_rollback; }
m_ssh_revoke() { load_config; dss_lock; dss_ssh_revoke "$1"; }
m_fw_confirm() { load_config; dss_fw_confirm; }
m_fw_rollback() { load_config; dss_fw_rollback; }
m_fw_enable() { load_config; dss_lock; dss_fw_enable_cmd; }
m_adopt() { load_config; dss_lock; dss_storage_adopt "$1"; }
m_format() { load_config; dss_lock; dss_storage_format "$1"; }

# ---- configuration wizard ------------------------------------------------------------------------------------
# Writes /etc/dentalos-server/server.conf (no secret). Defaults are DETECTED (administrator = the account that ran
# sudo, LAN, time zone, external USB disks); nothing is applied here.
dss_configure() {
  ui_title "Configuration du serveur"
  local f; f=$(dss_path "$DSS_CONF")
  if [ -f "$f" ]; then
    echo "Une configuration existe déjà ($DSS_CONF)."; ui_yes "La refaire (l'actuelle est conservée en copie) ?" || return 0
  fi
  # Defaults: the EXISTING configuration when there is one (its other settings are kept as they are), else detection.
  unset "${!CFG_@}" 2>/dev/null || true
  if [ -f "$f" ]; then
    # Validated in a subshell first: an invalid file is reported, never fatal for the menu.
    if ( dss_parse_kv "$f" CFG_ "$DSS_SERVER_KEYS" ) >/dev/null 2>&1; then dss_parse_kv "$f" CFG_ "$DSS_SERVER_KEYS"
    else echo "  configuration actuelle invalide : valeurs détectées proposées à la place"; fi
  fi
  dss_server_defaults
  local admin=${SUDO_USER:-$CFG_ADMIN_USER} key="" tz lan lanip iface ts tailnet disk ret fw ssh_pw
  [ "$admin" != root ] || admin=$CFG_ADMIN_USER
  [ ! -f "$f" ] || admin=$CFG_ADMIN_USER
  iface=$(dss_lan_iface); lanip=${CFG_SERVER_LAN_IP:-$(dss_lan_ip)}; lan=${CFG_LAN_SUBNETS:-$(dss_lan_subnets)}
  lan=${lan// /,}
  echo "Valeurs détectées : interface ${iface:-?}, adresse ${lanip:-?}, réseau ${lan:-?}, fuseau $(timedatectl show -p Timezone --value 2>/dev/null)."
  ui_ask admin "Compte administrateur (sudo) — de préférence le vôtre, déjà créé à l'installation d'Ubuntu" "$admin" || return 0
  local akeys; akeys=$(dss_user_home "$admin" 2>/dev/null)/.ssh/authorized_keys
  if [ -s "$(dss_path "$akeys")" ]; then echo "  $admin a déjà $(grep -c . "$(dss_path "$akeys")") clé(s) SSH autorisée(s) : conservées."
    ui_pubkey key "$admin" "Ajouter une autre clé publique personnelle pour $admin ?" || return 0
  else ui_pubkey key "$admin" "Clé publique SSH PERSONNELLE de l'administrateur" || return 0; fi
  [ -n "$key" ] || key=$CFG_ADMIN_PUBKEY_FILE
  # Time zone: the configured one; else the server's own when it was set deliberately; else Africa/Casablanca.
  local tzd=$CFG_TIMEZONE systz; systz=$(timedatectl show -p Timezone --value 2>/dev/null)
  if ! grep -qs '^TIMEZONE=' "$f" && [ -n "$systz" ] && [ "$systz" != Etc/UTC ] && [ "$systz" != UTC ]; then tzd=$systz; fi
  ui_ask tz "Fuseau horaire" "$tzd" || { ui_keys_drop; return 0; }
  ui_ask lan "Réseau(x) du cabinet autorisés (CIDR, séparés par des virgules)" "$lan" || { ui_keys_drop; return 0; }
  ui_ask lanip "Adresse LAN fixe du serveur (réservation DHCP dans la box)" "$lanip" || { ui_keys_drop; return 0; }
  # Never weakened by a re-run: yes/no defaults = existing values; password policy kept unless no key at all.
  ssh_pw=$CFG_SSH_DISABLE_PASSWORD
  if [ -z "$key" ] && [ ! -s "$(dss_path "$akeys")" ]; then
    ssh_pw=0; echo "  Aucune clé SSH : les mots de passe SSH resteront AUTORISÉS (sinon perte d'accès). Ajoutez une clé plus tard."
  fi
  fw=ufw; ui_yes "Gérer le pare-feu UFW (recommandé) ?" "$([ "$CFG_FIREWALL" = ufw ] && echo o || echo n)" || fw=skip
  ts=install; ui_yes "Installer Tailscale (accès distant sécurisé) ?" "$([ "$CFG_TAILSCALE" = install ] && echo o || echo n)" || ts=skip
  tailnet=""; [ "$ts" = skip ] || ui_ask tailnet "Nom du tailnet du cabinet (<nom>.ts.net, vide si inconnu)" "$CFG_TAILNET_NAME" || { ui_keys_drop; return 0; }
  echo; echo "Disques USB détectés (SSD de sauvegarde) :"
  local parts; parts=$(lsblk -rpno NAME,FSTYPE,UUID,SIZE,LABEL,TRAN 2>/dev/null | awk 'NF >= 3 && $3 ~ /-/' )
  printf '%s\n' "${parts:-  aucun système de fichiers détecté}" | sed 's/^/  /'
  ui_ask disk "UUID du système de fichiers du SSD de sauvegarde (vide = plus tard ; formatage : menu 7)" "$CFG_EXTERNAL_DISK_UUID" || { ui_keys_drop; return 0; }
  ui_ask ret "Rétention des sauvegardes (jours)" "$CFG_RETENTION_DAYS" || { ui_keys_drop; return 0; }
  local content k kept=""
  # Settings this wizard does not ask for are carried over unchanged from the existing file.
  local asked=" DSS_CONFIG_VERSION TIMEZONE ADMIN_USER ADMIN_PUBKEY_FILE LAN_SUBNETS SERVER_LAN_IP SSH_FROM SSH_DISABLE_PASSWORD FIREWALL TAILSCALE TAILNET_NAME EXTERNAL_DISK_UUID RETENTION_DAYS "
  for k in $DSS_SERVER_KEYS; do
    case "$asked" in *" $k "*) continue ;; esac
    local cv="CFG_$k"
    [ -f "$f" ] && grep -q "^$k=" "$f" && kept+=$'\n'"$k=${!cv}"
  done
  [ -f "$f" ] && grep -q '^ADMIN_SET_PASSWORD=' "$f" || kept+=$'\n'"ADMIN_SET_PASSWORD=keep"
  [ -f "$f" ] && grep -q '^APPS=' "$f" || kept+=$'\n'"APPS="
  content="$DSS_MARK — written by « configure » on $(dss_now). No secret. Schema: docs/configuration.md
DSS_CONFIG_VERSION=1
TIMEZONE=$tz
ADMIN_USER=$admin
ADMIN_PUBKEY_FILE=$key
LAN_SUBNETS=$lan
SERVER_LAN_IP=$lanip
SSH_FROM=$(if grep -qs '^SSH_FROM=' "$f"; then echo "$CFG_SSH_FROM"; else echo "lan$([ "$ts" = install ] && echo ,tailscale)"; fi)
SSH_DISABLE_PASSWORD=$ssh_pw
FIREWALL=$fw
TAILSCALE=$ts
TAILNET_NAME=$tailnet
EXTERNAL_DISK_UUID=$disk
RETENTION_DAYS=$ret$kept"
  echo; ui_title "Résumé"; printf '%s\n' "$content" | sed '1d; s/^/  /'
  ui_yes "Enregistrer cette configuration ?" || { ui_keys_drop; echo "annulé : rien n'a été écrit"; return 0; }
  # Validate BEFORE writing (a refused value never reaches the file; staged keys are installed only now).
  local tmp; tmp=$(mktemp); printf '%s\n' "$content" > "$tmp"; chmod 644 "$tmp"
  local pend; for pend in "${UI_PENDING_KEYS[@]}"; do sed -i "s#^ADMIN_PUBKEY_FILE=${pend#*|}\$#ADMIN_PUBKEY_FILE=${pend%%|*}#" "$tmp"; done
  ( dss_load_server_config "$tmp" ) || { rm -f "$tmp"; ui_keys_drop; echo "configuration refusée : rien n'a été écrit"; return 2; }
  printf '%s\n' "$content" > "$tmp"
  ui_keys_commit
  install -d -m 755 "$(dss_path /etc/dentalos-server)" "$(dss_path /etc/dentalos-server/apps.d)"
  [ ! -f "$f" ] || { dss_backup_file "$DSS_CONF"; cp -p "$f" "$f.$(dss_stamp).bak"; }
  install -m 644 "$tmp" "$f"; rm -f "$tmp"
  echo "configuration enregistrée : $DSS_CONF"
}

# ---- application environment wizard ------------------------------------------------------------------------------
dss_app_wizard() {
  ui_title "Nouvel environnement applicatif"
  echo "  1) DentalOS Local    2) Sanad    3) Application personnalisée"
  local c kind id user expose backend svc mem cpu key desc
  read -r -p "Profil [1] : " c || return 0
  case "${c:-1}" in
    1) kind=dentalos-local; id=cabinet; user=dentalos_local; expose="54/tcp:lan,64/tcp:lan"; backend=53; svc=svc:dentalos; mem=6G; cpu=250%; desc="DentalOS Local" ;;
    2) kind=sanad; id=sanad; user=sanad_app; expose=""; backend=53; svc=svc:sanad; mem=2G; cpu=100%; desc="Sanad" ;;
    3) kind=generic; id=""; user=""; expose=""; backend=""; svc=""; mem=2G; cpu=100%; desc="" ;;
    *) return 0 ;;
  esac
  ui_ask id "Identifiant de l'environnement (a-z, 0-9, -)" "$id" || return 0
  dss_valid_app_id "$id" || { echo "identifiant invalide"; return 0; }
  dss_reg_exists "$id" && echo "  $id existe déjà : ses réservations seront conservées (mise à jour des réglages)."
  [ -n "$user" ] || user=$(printf '%s' "$id" | tr '-' '_')
  ui_ask user "Compte Linux de l'application (nouveau compte, jamais un compte existant)" "$user" || return 0
  [ -n "$desc" ] || desc=$id
  ui_ask desc "Libellé (fiche d'accès client)" "$desc" || return 0
  ui_ask mem "Plafond mémoire" "$mem" || return 0
  ui_ask cpu "Plafond processeur (100% = 1 cœur)" "$cpu" || return 0
  ui_ask expose "Ports exposés au réseau du cabinet (décalages du bloc, ex. 54/tcp:lan ; vide = aucun)" "$expose" || return 0
  ui_ask backend "Port boucle locale servi par Tailscale (décalage, vide = aucun)" "$backend" || return 0
  ui_ask svc "Service Tailscale (svc:<nom>, vide = aucun)" "$svc" || return 0
  ui_pubkey key "$user" "Clé publique SSH du technicien pour ce compte (nécessaire pour lancer l'installateur de l'application)" || { ui_keys_drop; return 0; }
  local def=/etc/dentalos-server/apps.d/$id.conf content
  content="$DSS_MARK — application environment definition (no secret). Schema: docs/configuration.md
APP_ID=$id
APP_KIND=$kind
APP_USER=$user
APP_DESCRIPTION=$desc
SSH_PUBKEY_FILE=$key
MEMORY_MAX=$mem
CPU_QUOTA=$cpu
EXPOSE=$expose
BACKEND_PORT=$backend
TAILSCALE_SERVICE=$svc"
  # Simulation on a temporary copy pointing at the STAGED key (nothing is written before confirmation).
  local tmp pend; tmp=$(mktemp); printf '%s\n' "$content" > "$tmp"; chmod 644 "$tmp"
  for pend in "${UI_PENDING_KEYS[@]}"; do sed -i "s#^SSH_PUBKEY_FILE=${pend#*|}\$#SSH_PUBKEY_FILE=${pend%%|*}#" "$tmp"; done
  ( load_config; dss_load_app_def "$tmp" ) || { rm -f "$tmp"; ui_keys_drop; echo "définition refusée"; return 0; }
  ui_title "Simulation (rien n'est modifié)"
  ( DSS_DRY_RUN=1; load_config; app_prepare "$tmp" ) 2>&1 | grep -vE '^\s+\|' | tail -n 25
  ui_yes "Créer l'environnement $id maintenant ?" || { rm -f "$tmp"; ui_keys_drop; echo "annulé : rien n'a été écrit"; return 0; }
  ui_keys_commit
  printf '%s\n' "$content" > "$tmp"
  install -d -m 755 "$(dss_path /etc/dentalos-server/apps.d)"
  [ ! -f "$(dss_path "$def")" ] || cp -p "$(dss_path "$def")" "$(dss_path "$def").$(dss_stamp).bak"   # previous definition kept
  install -m 644 "$tmp" "$(dss_path "$def")"; rm -f "$tmp"
  ui_run "Environnement $id" m_app_add "$(dss_path "$def")"
}

# ---- sub-menus -----------------------------------------------------------------------------------------------------
menu_prepare() {
  ui_title "Préparation complète du système (13 étapes)"
  [ -f "$(dss_path "$DSS_CONF")" ] || { echo "Aucune configuration : lancement de l'assistant."; dss_configure || return; [ -f "$(dss_path "$DSS_CONF")" ] || return; }
  local n pending=""; for n in 01 02 03 04 05 06 07 08 09 10 11 12 13; do [ "$(dss_state_get "step_$n")" = done ] || pending+=" $n"; done
  if [ -n "$pending" ] && [ "$pending" != " 01 02 03 04 05 06 07 08 09 10 11 12 13" ]; then
    echo "Une préparation précédente est incomplète (étapes à faire :$pending)."
    ui_yes "Reprendre là où elle s'est arrêtée ?" && { ui_run "Reprise" cmd_resume; ui_pause; return; }
  fi
  cat <<EOF
Ce qui va être fait (configuration $DSS_CONF) :
  01 contrôle matériel (arrêt sans rien modifier si bloquant)   02 mises à jour (jamais de redémarrage)
  03 dépendances   04 Docker rootless   05 Compose   06 comptes et environnements listés (APPS)
  07 ordre de démarrage   08 SSH (retour arrière automatique 10 min)   09 pare-feu (désactivation auto 10 min)
  10 heure   11 stockage   12 Tailscale   13 diagnostic final
EOF
  ui_yes "Voir d'abord la simulation détaillée ?" && { ( DSS_DRY_RUN=1; cmd_init ) 2>&1 | grep -vE '^\s+\|' | less -R -F -X 2>/dev/null || true; }
  ui_yes "Lancer la préparation maintenant ?" || { echo "annulé : rien n'a été modifié"; return; }
  ui_run "Préparation" cmd_init
  echo "Si SSH ou le pare-feu attendent une confirmation : ouvrez une NOUVELLE connexion depuis votre poste, puis menu 5 / 6."
  ui_pause
}

menu_envs() {
  while :; do
    ui_title "Environnements existants"
    ( load_config; app_list ) 2>/dev/null | head -n 40
    echo; echo "  1) Vérifier un environnement   2) Conflits   3) Paramètres pour l'installateur   4) Plan de désinstallation (affiché seulement)   0) Retour"
    local c id; read -r -p "Choix : " c || return
    case "$c" in
      1) ui_ask id "Identifiant" "" && ui_run "Vérification de $id" m_app_verify "$id" ;;
      2) ui_run "Conflits" cmd_app conflicts ;;
      3) ui_ask id "Identifiant" "" && ( load_config; dss_reg_load "$id" && app_print_summary ) ;;
      4) ui_ask id "Identifiant" "" && ( load_config; app_uninstall_plan "$id" ) ;;
      0 | q | '') return ;;
    esac
    ui_pause
  done
}

menu_ssh() {
  while :; do
    ui_title "SSH et sécurité"
    echo "  1) Appliquer le durcissement SSH (étape 08)   2) Confirmer (après test d'une NOUVELLE connexion)   3) Annuler (retour arrière)"
    echo "  4) Lister les clés autorisées   5) Révoquer une clé   6) Comptes (étape 06)   0) Retour"
    local c k; read -r -p "Choix : " c || return
    case "$c" in
      1) ui_yes "Appliquer ? (garder cette session ouverte)" && ui_run "SSH" cmd_step 08 ;;
      2) ui_run "Confirmation SSH" m_ssh_confirm ;;
      3) ui_yes "Revenir à la configuration SSH précédente ?" && ui_run "Retour arrière SSH" m_ssh_rollback ;;
      4) ( load_config; dss_ssh_list ) ;;
      5) ui_ask k "Fichier .pub ou empreinte SHA256:… à révoquer" "" && ui_run "Révocation" m_ssh_revoke "$k" ;;
      6) ui_yes "Appliquer l'étape 06 (comptes) ?" && ui_run "Comptes" cmd_step 06 ;;
      0 | q | '') return ;;
    esac
    ui_pause
  done
}

menu_network() {
  while :; do
    ui_title "Réseau, pare-feu et Tailscale"
    echo "  1) Plan du pare-feu (lecture seule)   2) Préparer les règles (étape 09)   3) Confirmer le pare-feu   4) Désactiver UFW"
    echo "  8) Activer le pare-feu (APRÈS la recette des applications)"
    echo "  5) Installer / enrôler Tailscale (étape 12)   6) Commandes Tailscale Serve d'un environnement   7) Diagnostic réseau   0) Retour"
    local c id; read -r -p "Choix : " c || return
    case "$c" in
      1) ( load_config; dss_fw_plan ) ;;
      2) ui_yes "Appliquer les règles (UFW jamais réinitialisé) ?" && ui_run "Pare-feu" cmd_step 09 ;;
      3) ui_run "Confirmation pare-feu" m_fw_confirm ;;
      4) ui_yes "Désactiver UFW (règles conservées) ?" && ui_run "UFW" m_fw_rollback ;;
      8) ui_yes "Recette des applications faite (accès LAN, Tailscale, SSH) ? Activer UFW maintenant ?" && ui_run "Activation du pare-feu" m_fw_enable ;;
      5) ui_run "Tailscale" cmd_step 12 ;;
      6) ui_ask id "Identifiant" "" && ( load_config; dss_reg_load "$id" && dss_ts_serve_commands ) ;;
      7) ( load_config; DSS_CHK=(); dss_network_check ) ;;
      0 | q | '') return ;;
    esac
    ui_pause
  done
}

menu_storage() {
  while :; do
    ui_title "Stockage et sauvegardes"
    echo "  1) Organisation des disques et LVM (lecture seule)   2) Disques candidats au SSD de sauvegarde"
    echo "  3) Appliquer le stockage (étape 11)   4) Formater un SSD de sauvegarde (IRRÉVERSIBLE)   5) Procédure d'extension LVM"
    echo "  6) Reprendre le dossier de sauvegarde d'un serveur précédent (reprise après sinistre)   0) Retour"
    local c d; read -r -p "Choix : " c || return
    case "$c" in
      1) ( load_config; dss_storage_layout ) ;;
      2) ( load_config; dss_storage_disks ) ;;
      3) ui_run "Stockage" cmd_step 11 ;;
      4) ui_ask d "Périphérique (de préférence /dev/disk/by-id/usb-…)" "" && ui_run "Formatage" m_format "$d" ;;
      5) dss_lvm_procedure ;;
      6) ui_ask d "Identifiant de l'environnement" "" && ui_run "Reprise du dossier de sauvegarde" m_adopt "$d" ;;
      0 | q | '') return ;;
    esac
    ui_pause
  done
}

menu_services() {
  ui_title "Services et résilience"
  ( load_config; DSS_CHK=(); step_07_check; step_04_check ) 2>/dev/null | grep -vE '^\s*$'
  echo; echo "Unités système en échec : $(systemctl --failed --no-legend --plain 2>/dev/null | awk '{ printf "%s ", $1 }')"
  [ -f "$(dss_path /var/run/reboot-required)" ] && echo "Redémarrage nécessaire (jamais automatique) : à planifier avec le propriétaire."
  ui_yes "Réappliquer l'étape 07 (ordre de démarrage, journal) ?" && ui_run "Systemd" cmd_step 07
  ui_pause
}

menu_access() {
  ui_title "Fiches d'accès client"
  ( load_config; app_list ) 2>/dev/null | sed -n '1,12p'
  local id; ui_ask id "Identifiant de l'environnement" "" || return
  ( load_config; access_sheet "$id" ); ui_pause
}

menu_report() {
  ui_title "Rapport de conformité (DentalOS Server Check)"
  ui_run "Diagnostic" m_check
  echo "Le rapport JSON (DentalOS Dashboard) est dans $DSS_LOGDIR/reports/latest.json."
  ui_pause
}

menu() {
  local c
  while :; do
    cat <<EOF

${C_B}DENTALOS SERVER SETUP V1${C_0}  ($DSS_VERSION — $(hostname) — $([ -f "$(dss_path "$DSS_CONF")" ] && echo "configuré" || echo "non configuré"))

  1. Diagnostic initial du serveur (aucune modification)
  2. Préparation complète du système
  3. Ajouter un environnement applicatif
  4. Gérer les environnements existants
  5. Configurer SSH et sécurité
  6. Configurer le réseau et Tailscale
  7. Configurer le stockage et les sauvegardes
  8. Vérifier les services et la résilience
  9. Générer les fiches d'accès
 10. Générer le rapport de conformité
  c. Modifier la configuration du serveur     l. Liste de contrôle manuelle (BIOS, onduleur)
  0. Quitter
EOF
    read -r -p "Choix : " c || return 0
    case "$c" in
      1) ui_run "Diagnostic" m_check; ui_pause ;;
      2) menu_prepare ;;
      3) dss_app_wizard; ui_pause ;;
      4) menu_envs ;;
      5) menu_ssh ;;
      6) menu_network ;;
      7) menu_storage ;;
      8) menu_services ;;
      9) menu_access ;;
      10) menu_report ;;
      c | C) dss_configure; ui_pause ;;
      l | L) step_01_manual_checklist; ui_pause ;;
      0 | q | Q) return 0 ;;
    esac
  done
}
