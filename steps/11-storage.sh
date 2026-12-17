# Step 11 — storage. SOURCED. Layout: docs/stockage.md.
#
#   /etc/dentalos-server/          configuration, registry (no secret)            root 755
#   /var/lib/dentalos-server/      state, backups of files Server Setup rewrote     root 700
#   /var/log/dentalos-server/      setup log, check reports (txt + json)            root 700
#   /home/<app account>/           EVERYTHING of one application: its Docker data (~/.local/share/docker), its
#                                  data, logs, update snapshots, PRA packages, AI models, certificates, secrets —
#                                  as its installer lays them out (DentalOS: ~/dentalos/…)            <app> 700
#   <BACKUP_MOUNT>/                external backup SSD, mounted by UUID (nofail)    root 755
#   <BACKUP_MOUNT>/<name>/         backups of ONE application                                <app> 700
#                                  <name> = the Linux account for DentalOS Local (its installer accepts only
#                                  /mnt/dentalos-backup/<account> for a client instance, STD-09), the identifier otherwise
#
# The external disk is identified by its file-system UUID only. While it is NOT mounted, the empty mount point
# is immutable (chattr +i): nothing can be written by mistake on the internal SSD in its place.
# Never formats without `storage format` + typed confirmation of the disk's serial number; never deletes or
# moves a backup; never changes an application's backup format.

# shellcheck shell=bash
step_11_title() { echo "Configuration du stockage"; }

# Mount point of the backup disk's line in /etc/fstab (empty when the UUID is not declared).
dss_fstab_backup_target() { awk -v u="UUID=$CFG_EXTERNAL_DISK_UUID" '$1 == u { print $2; exit }' "$(dss_path /etc/fstab)" 2>/dev/null; }
dss_backup_mounted() { findmnt -rno SOURCE,TARGET "$CFG_BACKUP_MOUNT" >/dev/null 2>&1 && [ "$(findmnt -rno UUID --target "$CFG_BACKUP_MOUNT" 2>/dev/null)" = "$CFG_EXTERNAL_DISK_UUID" ]; }
dss_backup_needed_gb() ( # sum(BACKUP_DAILY_GB x RETENTION_DAYS) x 1.2, integer GB
  local id t=0
  for id in $(dss_reg_ids); do dss_reg_load "$id" && t=$(awk -v t="$t" -v d="${R_BACKUP_DAILY_GB:-0}" 'BEGIN { print t + d }'); done
  awk -v t="$t" -v r="$CFG_RETENTION_DAYS" 'BEGIN { printf "%d", t * r * 1.2 + 0.999 }'
)

step_11_apply() {
  dss_mkdir "$DSS_ETC" 755 -; dss_mkdir "$DSS_ETC/apps.d" 755 -; dss_mkdir "$DSS_ETC/registry" 755 -
  dss_mkdir "$DSS_VAR" 700 -; dss_mkdir "$DSS_LOGDIR" 700 -
  if [ -z "$CFG_EXTERNAL_DISK_UUID" ]; then
    warn "EXTERNAL_DISK_UUID vide : aucun disque de sauvegarde configuré. Disques candidats : dentalos-server-setup storage disks"
    return 0
  fi
  local dev fstype; dev=$(blkid -U "$CFG_EXTERNAL_DISK_UUID" 2>/dev/null || true)
  if [ -z "$dev" ]; then warn "disque de sauvegarde UUID=$CFG_EXTERNAL_DISK_UUID absent (débranché ?) : montage déclaré quand même (nofail)"
  else
    fstype=$(blkid -s TYPE -o value "$dev" 2>/dev/null)
    case "$fstype" in ext4 | xfs | btrfs) ;; *) die "disque de sauvegarde $dev en ${fstype:-?} : ext4 attendu (droits par application impossibles) — voir storage format" ;; esac
    local disk; disk=$(lsblk -no PKNAME "$dev" 2>/dev/null | head -n 1)
    [ "$(findmnt -no SOURCE / | sed 's/\[.*//')" != "$dev" ] || die "$dev est le disque système : refusé"
    say "disque de sauvegarde : $dev ($fstype, $(lsblk -dno SIZE,MODEL "/dev/$disk" 2>/dev/null | xargs))"
  fi
  # fstab entry by UUID; nofail = a missing disk never blocks the boot.
  local line="UUID=$CFG_EXTERNAL_DISK_UUID $CFG_BACKUP_MOUNT ${fstype:-ext4} defaults,nofail,noatime,x-systemd.device-timeout=10s 0 2"
  local fmp; fmp=$(dss_fstab_backup_target)
  if [ -n "$fmp" ] && [ "$fmp" != "$CFG_BACKUP_MOUNT" ]; then
    die "/etc/fstab monte le disque de sauvegarde (UUID=$CFG_EXTERNAL_DISK_UUID) sur $fmp, la configuration attend $CFG_BACKUP_MOUNT : rien modifié — à corriger avec l'éditeur (ligne de /etc/fstab et BACKUP_MOUNT, ensemble)"
  elif [ -n "$fmp" ]; then say "/etc/fstab : montage du disque de sauvegarde déjà déclaré"
  elif grep -qsE "[[:space:]]$CFG_BACKUP_MOUNT[[:space:]]" "$(dss_path /etc/fstab)"; then die "/etc/fstab monte déjà autre chose sur $CFG_BACKUP_MOUNT : à examiner"
  else
    dss_backup_file /etc/fstab
    if [ "$DSS_DRY_RUN" = 1 ]; then act "ajouter à /etc/fstab : $line" true
    else printf '%s (step 11): external backup disk, by UUID, never blocking the boot\n%s\n' "$DSS_MARK" "$line" >> "$(dss_path /etc/fstab)"; systemctl daemon-reload; say "/etc/fstab : $line"; fi
  fi
  local mp; mp=$(dss_path "$CFG_BACKUP_MOUNT")
  if ! findmnt -rno TARGET "$CFG_BACKUP_MOUNT" >/dev/null 2>&1; then
    [ -d "$mp" ] || act "créer le point de montage $CFG_BACKUP_MOUNT" install -d -m 755 "$mp"
    if [ -n "$(ls -A "$mp" 2>/dev/null)" ]; then warn "$CFG_BACKUP_MOUNT non monté mais NON vide : rien d'écrasé, à examiner (sauvegardes écrites sur le SSD interne ?)"
    else
      lsattr -d "$mp" 2>/dev/null | cut -c5 | grep -q i || act "point de montage immuable tant que le disque est absent (aucune écriture sur le SSD interne)" chattr +i "$mp"
      [ -z "$dev" ] || act "monter le disque de sauvegarde" mount "$CFG_BACKUP_MOUNT"
    fi
  fi
  if dss_backup_mounted; then
    dss_mkdir "$CFG_BACKUP_MOUNT" 755 root:root
    [ -f "$mp/.dentalos-backup-volume" ] || printf '%s (step 11)\nUUID=%s\nPREPARED=%s\n' "$DSS_MARK" "$CFG_EXTERNAL_DISK_UUID" "$(dss_now)" | write_file "$CFG_BACKUP_MOUNT/.dentalos-backup-volume" 644 -
  fi
  # The folder handed over to the application's installer follows (an rc.4 registry and handoff.env hold
  # <mount>/<app-id> for DentalOS Local). Registry and handoff.env are compared separately: a failed write is retried.
  local id old busy; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
    old=$R_BACKUP_DIR; app_storage_setup
    [ "$R_BACKUP_DIR" != "$old" ] || { [ "$R_STATUS" = prepared ] && [ "$(dss_handoff_backup_dir)" != "$R_BACKUP_DIR" ]; } || continue
    if busy=$(dss_app_busy); then warn "$id : opération DentalOS en cours (verrou $busy) — dossier de sauvegarde mis à jour au prochain passage de l'étape 11"; continue; fi
    if [ "$DSS_DRY_RUN" = 1 ]; then say "[simulation] $id : registre et handoff.env → DSS_BACKUP_DIR=${R_BACKUP_DIR:-vide}"; continue; fi
    [ "$R_BACKUP_DIR" = "$old" ] || dss_reg_write "$id"
    if [ "$R_STATUS" = prepared ]; then
      if app_handoff_write; then say "$id : dossier de sauvegarde ${R_BACKUP_DIR:-aucun} (registre et handoff.env mis à jour)"
      else warn "$id : handoff.env non réécrit (voir ci-dessus) — contrôle $id:backup-handoff"; fi
    else say "$id : dossier de sauvegarde ${R_BACKUP_DIR:-aucun} (registre mis à jour ; handoff.env écrit à la fin de la préparation)"; fi
  done
}

# Backup folder name on the external disk: the Linux account for DentalOS Local (its installer accepts only
# /mnt/dentalos-backup/<account> for a client instance, STD-09), the environment identifier for the other applications
# (unchanged since rc.4).
dss_backup_name() { if [ "$R_APP_KIND" = dentalos-local ]; then echo "$R_APP_USER"; else echo "$R_APP_ID"; fi; }
dss_handoff_backup_dir() { sed -n 's/^DSS_BACKUP_DIR=//p' "$(dss_path "$R_HOME/.config/dentalos-server/handoff.env")" 2>/dev/null; }

app_storage_setup() { # registry in R_*: the application's own backup folder on the external disk. A folder that belongs
  # to another account, or that root owns and is not empty, is never taken over.
  [ -n "$CFG_EXTERNAL_DISK_UUID" ] || return 0
  R_BACKUP_DIR="$CFG_BACKUP_MOUNT/$(dss_backup_name)"
  if dss_backup_mounted; then
    local d o; d=$(dss_path "$R_BACKUP_DIR"); o=$(stat -c %U "$d" 2>/dev/null || true)
    if [ -n "$o" ] && [ "$o" != "$R_APP_USER" ] && { [ "$o" != root ] || [ -n "$(ls -A "$d" 2>/dev/null)" ]; }; then
      local hint="à examiner"; [ "$o" = root ] || hint="dossier d'un serveur précédent (reprise après sinistre) : sudo dentalos-server-setup storage adopt $R_APP_ID"
      # DentalOS Local: an empty DSS_BACKUP_DIR would let its installer fall back on that same folder. During a
      # preparation: stop; otherwise (step 11 alone) the path handed over is kept — the installer finds the folder not
      # writable and writes nothing — and the diagnostic reports <id>:backup-dir as blocking.
      if [ "$R_APP_KIND" = dentalos-local ]; then
        [ "${DSS_IN_PREPARE:-0}" != 1 ] || die "$R_BACKUP_DIR existe déjà et appartient à $o : non repris pour $R_APP_ID — $hint"
        warn "$R_BACKUP_DIR existe déjà et appartient à $o : non repris pour $R_APP_ID — $hint"; return 0
      fi
      warn "$R_BACKUP_DIR existe déjà et appartient à $o : non repris pour $R_APP_ID ($hint)"; R_BACKUP_DIR=""; return 0
    fi
    dss_mkdir "$R_BACKUP_DIR" 700 "$R_APP_USER:$R_APP_USER"
    [ "$(dss_backup_name)" = "$R_APP_ID" ] || [ ! -d "$(dss_path "$CFG_BACKUP_MOUNT/$R_APP_ID")" ] \
      || warn "ancien dossier $CFG_BACKUP_MOUNT/$R_APP_ID (Server Setup rc.4) conservé tel quel : ses sauvegardes sont à reprendre par la procédure de l'application"
  else warn "disque de sauvegarde non monté : dossier $R_BACKUP_DIR créé au prochain passage de l'étape 11"; fi
}

# storage adopt <id>: takes over, for the account of <id>, the backup folder that a PREVIOUS server left on the SSD
# (disaster recovery on a new server: same folder name, owned by a UID that has no account here). Never a folder of
# an existing account, never a root-owned one; interactive, after a summary and the typed account name.
dss_storage_adopt() {
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  [ -n "$CFG_EXTERNAL_DISK_UUID" ] && dss_backup_mounted || die "disque de sauvegarde non monté sur $CFG_BACKUP_MOUNT : rien à reprendre"
  local busy; busy=$(dss_app_busy) && die "$1 : opération DentalOS en cours (verrou $busy) — réessayer après"
  local dir="$CFG_BACKUP_MOUNT/$(dss_backup_name)" d uid owner
  d=$(dss_path "$dir"); [ -d "$d" ] && [ ! -L "$d" ] || die "$dir : dossier absent (rien à reprendre)"
  uid=$(stat -c %u "$d"); owner=$(stat -c %U "$d")
  [ "$owner" != "$R_APP_USER" ] || { say "$dir appartient déjà à $R_APP_USER : rien à faire"; return 0; }
  [ "$uid" != 0 ] || die "$dir appartient à root : non repris (à examiner)"
  getent passwd "$uid" >/dev/null && die "$dir appartient au compte existant $owner (uid $uid) : jamais repris pour une autre application"
  # Every entry must belong to that same orphan UID, on the same file system, without hard links (a hard link could be a
  # file of another application on the same disk): anything else is listed and the takeover refused.
  local odd; odd=$(find "$d" -xdev \( ! -uid "$uid" -o \( ! -type d -links +1 \) \) -printf '%u %n %P\n' 2>/dev/null | head -n 5)
  [ -z "$odd" ] || die "$dir contient des entrées d'un autre propriétaire ou des liens physiques : non repris (à examiner) — $(printf '%s' "$odd" | tr '\n' ';')"
  [ -z "$(find "$d" -mindepth 1 -type d -exec mountpoint -q {} \; -print 2>/dev/null | head -n 1)" ] || die "$dir contient un point de montage : non repris"
  [ "$DSS_NONINTERACTIVE" != 1 ] && [ -t 0 ] || die "reprise du dossier de sauvegarde : mode interactif obligatoire"
  echo; echo "Dossier laissé par un serveur précédent : $dir (uid $uid, sans compte sur ce serveur)"
  echo "  contenu : $(find "$d" -xdev -type f 2>/dev/null | wc -l) fichier(s), $(du -sh "$d" 2>/dev/null | cut -f1), plus récent : $(find "$d" -xdev -type f -printf '%TY-%Tm-%Td %TH:%TM %P\n' 2>/dev/null | sort | tail -n 1)"
  echo "  il sera attribué à $R_APP_USER (dossier 700, fichiers inchangés) ; rien n'est déplacé ni supprimé."
  dss_confirm_typed "$R_APP_USER" "Reprise du dossier de sauvegarde pour $1." || die "confirmation incorrecte : rien n'a été fait"
  act "attribuer $dir à $R_APP_USER" chown -R --no-dereference "$R_APP_USER:$R_APP_USER" "$d"
  act "dossier $dir en 700" chmod 700 "$d"
  [ "$DSS_DRY_RUN" = 1 ] && return 0
  dss_log "INFO storage adopt $1 : $dir uid $uid -> $R_APP_USER"
  say "fait. Relancer la préparation de $1 (app add), qui reprend le dossier et écrit handoff.env."
}

# storage disks: candidate external disks (read-only).
dss_storage_disks() {
  echo "Disques (le disque système est marqué) :"
  lsblk -o NAME,TRAN,SIZE,TYPE,FSTYPE,UUID,MOUNTPOINT,MODEL,SERIAL 2>/dev/null | sed 's/^/  /'
  echo; echo "Renseigner EXTERNAL_DISK_UUID=<UUID de la partition> dans la configuration, puis relancer l'étape 11."
  echo "Disque neuf sans partition ext4 : sudo dentalos-server-setup storage format /dev/disk/by-id/<…> (confirmation par numéro de série)."
}

# storage format <device>: IRREVERSIBLE. Interactive only, never in non-interactive mode, never --yes.
dss_storage_format() {
  local dev=$1 real serial disk
  [ -b "$dev" ] || usage_die "périphérique bloc attendu (de préférence /dev/disk/by-id/usb-…) : $dev"
  real=$(readlink -f "$dev"); disk=$(lsblk -dno PKNAME "$real" 2>/dev/null); [ -n "$disk" ] && real="/dev/$disk"
  [ "$DSS_NONINTERACTIVE" != 1 ] && [ -t 0 ] || die "formatage : mode interactif obligatoire (jamais automatique)"
  # Every disk under / (through LVM, LUKS, RAID: lsblk -s walks the dependency tree up to the disks).
  local sysdisks; sysdisks=$(lsblk -nsro NAME,TYPE "$(findmnt -no SOURCE / | sed 's/\[.*//')" 2>/dev/null | awk '$2 == "disk" { print $1 }')
  ! printf '%s\n' "$sysdisks" | grep -qx "$(basename "$real")" || die "$real porte le système : refusé"
  local m; for m in $(lsblk -nro NAME "$real"); do findmnt -rno SOURCE | grep -q "/$m$" && die "$real contient $m, monté : refusé"; done
  lsblk -nro MOUNTPOINT "$real" | grep -q . && die "$real a une partition montée : démonter d'abord (et vérifier qu'elle ne contient pas de sauvegardes)"
  [ "$(lsblk -dno TRAN "$real")" = usb ] || warn "$real n'est pas un disque USB : vérifier deux fois"
  serial=$(lsblk -dno SERIAL "$real" | xargs)
  echo; lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,MODEL,SERIAL "$real"; echo
  [ -z "$(lsblk -nro FSTYPE "$real" | grep .)" ] || warn "ce disque contient des systèmes de fichiers : TOUT sera effacé"
  dss_confirm_typed "${serial:-EFFACER $(basename "$real")}" "EFFACEMENT DÉFINITIF de $real ($(lsblk -dno SIZE,MODEL "$real" | xargs))." || die "confirmation incorrecte : rien n'a été fait"
  dss_confirm_typed "FORMATER" "Dernière confirmation." || die "annulé : rien n'a été fait"
  act "table de partitions GPT sur $real" parted -s "$real" mklabel gpt mkpart dentalos-backup ext4 1MiB 100%
  udevadm settle; sleep 1
  local part; part=$(lsblk -nrpo NAME,TYPE "$real" | awk '$2 == "part" { print $1; exit }')
  act "ext4 sur $part (étiquette DENTALOS-BKP)" mkfs.ext4 -q -L DENTALOS-BKP -m 1 "$part"
  udevadm settle
  say "fait. UUID à reporter dans EXTERNAL_DISK_UUID : $(blkid -s UUID -o value "$part")"
}

step_11_check() {
  local p pct
  for p in / /home /var; do
    pct=$(df -P "$p" 2>/dev/null | awk 'NR == 2 { sub(/%/, "", $5); print $5 }'); [[ "$pct" =~ ^[0-9]+$ ]] || continue
    if [ "$pct" -ge "$CFG_DISK_CRIT_PCT" ]; then chk 11 "disk-usage:$p" block FAIL "$p plein à $pct % (seuil critique $CFG_DISK_CRIT_PCT %)"
    elif [ "$pct" -ge "$CFG_DISK_WARN_PCT" ]; then chk 11 "disk-usage:$p" reco WARN "$p plein à $pct % (seuil $CFG_DISK_WARN_PCT %)"
    else chk 11 "disk-usage:$p" reco OK "$p : $pct %"; fi
  done
  [ "$(stat -c %a "$(dss_path "$DSS_VAR")" 2>/dev/null)" = 700 ] && [ "$(stat -c %a "$(dss_path "$DSS_LOGDIR")" 2>/dev/null)" = 700 ] \
    && chk 11 system-dirs reco OK "$DSS_VAR et $DSS_LOGDIR en 700" || chk 11 system-dirs reco WARN "dossiers d'état/journaux absents ou trop ouverts"

  local id ex need_disk=""; for id in $(dss_reg_ids); do dss_reg_load "$id" && [ "$R_APP_KIND" = dentalos-local ] || continue
    ex=$(dss_state_get "backup_exempt_$id")
    if [ "$ex" = lab ]; then chk 11 "$id:backup-exempt" reco WARN "exemption LABORATOIRE du disque de sauvegarde (BACKUP_EXEMPT=lab) : interdite chez un client"
    else need_disk+=" $id"; fi
  done
  if [ -z "$CFG_EXTERNAL_DISK_UUID" ]; then
    if [ -n "$need_disk" ]; then chk 11 backup-disk block FAIL "aucun disque de sauvegarde externe configuré, obligatoire pour DentalOS Local :$need_disk (EXTERNAL_DISK_UUID)"
    else chk 11 backup-disk reco WARN "aucun disque de sauvegarde externe configuré (EXTERNAL_DISK_UUID)"; fi
  else
    # Disk configured but unusable: blocking when a (non-exempt) DentalOS Local environment depends on it (A8, DSS-D04).
    local dev lv=reco; [ -z "$need_disk" ] || lv=block; dev=$(blkid -U "$CFG_EXTERNAL_DISK_UUID" 2>/dev/null || true)
    if [ -z "$dev" ]; then chk 11 backup-disk $lv FAIL "disque de sauvegarde absent (UUID=$CFG_EXTERNAL_DISK_UUID) : le rebrancher, puis sudo mount -a"
    elif ! dss_backup_mounted; then chk 11 backup-disk $lv FAIL "disque présent ($dev) mais NON monté sur $CFG_BACKUP_MOUNT : sudo mount -a"
    else
      local opts size used avail; opts=$(findmnt -no OPTIONS --target "$CFG_BACKUP_MOUNT")
      case ",$opts," in *,ro,*) chk 11 backup-disk $lv FAIL "disque de sauvegarde monté en LECTURE SEULE (erreurs ? fsck)" ;;
        *) if (umask 077; : > "$(dss_path "$CFG_BACKUP_MOUNT")/.dss-write-test") 2>/dev/null; then rm -f "$(dss_path "$CFG_BACKUP_MOUNT")/.dss-write-test"; chk 11 backup-disk $lv OK "$dev monté sur $CFG_BACKUP_MOUNT, inscriptible"
           else chk 11 backup-disk $lv FAIL "écriture impossible sur $CFG_BACKUP_MOUNT"; fi ;; esac
      read -r size used avail pct <<< "$(df -BG -P "$CFG_BACKUP_MOUNT" | awk 'NR == 2 { gsub(/G/, ""); sub(/%/, "", $5); print $2, $3, $4, $5 }')"
      if [ "$pct" -ge "$CFG_DISK_CRIT_PCT" ]; then chk 11 backup-usage reco FAIL "disque de sauvegarde plein à $pct %"
      elif [ "$pct" -ge "$CFG_DISK_WARN_PCT" ]; then chk 11 backup-usage reco WARN "disque de sauvegarde plein à $pct %"
      else chk 11 backup-usage reco OK "${used} Go utilisés sur ${size} Go ($pct %)"; fi
      local need; need=$(dss_backup_needed_gb)
      [ "$need" -le "$size" ] && chk 11 backup-retention reco OK "rétention ${CFG_RETENTION_DAYS} j estimée à ${need} Go ≤ ${size} Go (à confirmer par mesure réelle)" \
        || chk 11 backup-retention reco WARN "rétention ${CFG_RETENTION_DAYS} j estimée à ${need} Go > ${size} Go : disque plus grand ou rétention plus courte"
      local id d; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
        d="$CFG_BACKUP_MOUNT/$(dss_backup_name)"
        local bo; bo=$(stat -c %U "$(dss_path "$d")" 2>/dev/null)
        if [ "$(stat -c '%U %a' "$(dss_path "$d")" 2>/dev/null)" = "$R_APP_USER 700" ]; then chk 11 "$id:backup-dir" reco OK "$d ($R_APP_USER, 700)"
        elif [ "$R_APP_KIND" = dentalos-local ] && [ -n "$bo" ] && [ "$bo" != "$R_APP_USER" ] && { [ "$bo" != root ] || [ -n "$(ls -A "$(dss_path "$d")" 2>/dev/null)" ]; }; then
          chk 11 "$id:backup-dir" block FAIL "$d appartient à $bo : non repris ($([ "$bo" = root ] && echo 'à examiner' || echo "dossier d'un serveur précédent : storage adopt $id"))"
        else chk 11 "$id:backup-dir" reco WARN "$d absent ou permissions incorrectes"; fi
        [ "$(dss_backup_name)" = "$R_APP_ID" ] || [ ! -d "$(dss_path "$CFG_BACKUP_MOUNT/$R_APP_ID")" ] \
          || chk 11 "$id:backup-legacy" reco WARN "ancien dossier $CFG_BACKUP_MOUNT/$R_APP_ID (rc.4) présent : sauvegardes à reprendre par la procédure de l'application"
      done
    fi
    local id h d; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
      d="$CFG_BACKUP_MOUNT/$(dss_backup_name)"; h=$(dss_handoff_backup_dir)
      [ "$R_BACKUP_DIR" = "$d" ] && { [ "$R_STATUS" != prepared ] || [ "$h" = "$d" ]; } \
        || chk 11 "$id:backup-handoff" reco WARN "registre BACKUP_DIR=${R_BACKUP_DIR:-vide}, handoff.env DSS_BACKUP_DIR=${h:-vide} ; attendu $d (relancer l'étape 11)"
      [ "$R_APP_KIND" != dentalos-local ] || [ "$CFG_BACKUP_MOUNT" = /mnt/dentalos-backup ] || [ "$(dss_state_get "backup_exempt_$id")" = lab ] \
        || chk 11 "$id:backup-std" block FAIL "BACKUP_MOUNT=$CFG_BACKUP_MOUNT : DentalOS Installer (instance client) exige /mnt/dentalos-backup/$R_APP_USER"
    done
    local fmp; fmp=$(dss_fstab_backup_target)
    if [ -n "$fmp" ] && [ "$fmp" != "$CFG_BACKUP_MOUNT" ]; then chk 11 backup-fstab reco FAIL "/etc/fstab monte le disque sur $fmp, la configuration attend $CFG_BACKUP_MOUNT (à corriger avec l'éditeur)"
    elif grep -qs "UUID=$CFG_EXTERNAL_DISK_UUID.*nofail" "$(dss_path /etc/fstab)"; then chk 11 backup-fstab reco OK "montage par UUID sur $CFG_BACKUP_MOUNT, nofail (démarrage jamais bloqué)"
    else chk 11 backup-fstab reco WARN "montage par UUID absent de /etc/fstab ou sans nofail"; fi
  fi
  local id h u; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
    u=$(timeout 30 du -sxBG "$(dss_path "$R_HOME")" 2>/dev/null | awk '{ sub(/G/, "", $1); print $1 }')
    [ -n "$u" ] || continue
    [ "$u" -le "$R_DISK_BUDGET_GB" ] && chk 11 "$id:disk-budget" reco OK "${u} Go utilisés (budget ${R_DISK_BUDGET_GB} Go)" \
      || chk 11 "$id:disk-budget" reco WARN "${u} Go utilisés > budget ${R_DISK_BUDGET_GB} Go (instantanés, images, journaux)"
  done
  return 0
}

# storage layout: disks, file systems and LVM (READ-ONLY).
dss_storage_layout() {
  echo "Disques et volumes :"; lsblk -o NAME,TYPE,SIZE,FSTYPE,MOUNTPOINTS,MODEL 2>/dev/null | sed 's/^/  /'
  echo; echo "Systèmes de fichiers :"; df -h -x tmpfs -x devtmpfs -x overlay -x squashfs 2>/dev/null | sed 's/^/  /'
  if have vgs && [ -n "$(vgs --noheadings 2>/dev/null)" ]; then
    echo; echo "LVM — groupes de volumes (VFree = espace libre pour agrandir à chaud) :"; vgs 2>/dev/null | sed 's/^/  /'
    echo; echo "LVM — volumes :"; lvs -o lv_name,vg_name,lv_size,lv_path 2>/dev/null | sed 's/^/  /'
  else echo; echo "Pas de LVM : agrandir un système de fichiers demande un repartitionnement (hors Server Setup)."; fi
  echo; echo "Les données des applications sont sous /home/<compte> : c'est ce système de fichiers qu'il faut dimensionner."
}

# LVM extension procedure: PRINTED, never executed (a resize is a deliberate, separate decision).
dss_lvm_procedure() {
  local hdev lv vg; hdev=$(findmnt -no SOURCE --target /home 2>/dev/null | sed 's/\[.*//')
  lv=$(lvs --noheadings -o lv_path "$hdev" 2>/dev/null | xargs); vg=$(lvs --noheadings -o vg_name "$hdev" 2>/dev/null | xargs)
  cat <<EOP
Procédure d'extension d'un volume LVM (NON exécutée par Server Setup — à lancer vous-même, après lecture) :
  1. Vérifier l'espace libre du groupe :      sudo vgs ${vg:-<groupe>}
  2. Sauvegarde récente des applications vérifiée (menu de chaque application).
  3. Agrandir le volume ET son système de fichiers, à chaud (ext4/xfs) :
       sudo lvextend -r -L +50G ${lv:-/dev/<groupe>/<volume de /home>}
     (-r = resize2fs/xfs_growfs automatique ; ne jamais réduire un volume en service.)
  4. Contrôler :                              df -h /home && sudo dentalos-server-check
Si le groupe n'a plus d'espace libre : ajouter un disque (pvcreate, vgextend) — opération à planifier, hors V1.
EOP
}
