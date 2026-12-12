# Step 11 — storage. SOURCED. Layout: docs/stockage.md.
#
#   /etc/dentalos-server/          configuration, registry (no secret)            root 755
#   /var/lib/dentalos-server/      state, backups of files Server Setup rewrote     root 700
#   /var/log/dentalos-server/      setup log, check reports (txt + json)            root 700
#   /home/<app account>/           EVERYTHING of one application: its Docker data (~/.local/share/docker), its
#                                  data, logs, update snapshots, PRA packages, AI models, certificates, secrets —
#                                  as its installer lays them out (DentalOS: ~/dentalos/…)            <app> 700
#   <BACKUP_MOUNT>/                external backup SSD, mounted by UUID (nofail)    root 755
#   <BACKUP_MOUNT>/<app-id>/       backups of ONE application                       <app> 700
#
# The external disk is identified by its file-system UUID only. While it is NOT mounted, the empty mount point
# is immutable (chattr +i): nothing can be written by mistake on the internal SSD in its place.
# Never formats without `storage format` + typed confirmation of the disk's serial number; never deletes or
# moves a backup; never changes an application's backup format.

# shellcheck shell=bash
step_11_title() { echo "Configuration du stockage"; }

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
  if grep -qs "UUID=$CFG_EXTERNAL_DISK_UUID[[:space:]]" "$(dss_path /etc/fstab)"; then say "/etc/fstab : montage du disque de sauvegarde déjà déclaré"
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
    local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_storage_setup; done
  fi
}

app_storage_setup() { # registry in R_*: the application's own backup folder on the external disk
  [ -n "$CFG_EXTERNAL_DISK_UUID" ] || return 0
  R_BACKUP_DIR="$CFG_BACKUP_MOUNT/$R_APP_ID"
  if dss_backup_mounted; then dss_mkdir "$R_BACKUP_DIR" 700 "$R_APP_USER:$R_APP_USER"
  else warn "disque de sauvegarde non monté : dossier $R_BACKUP_DIR créé au prochain passage de l'étape 11"; fi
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

  if [ -z "$CFG_EXTERNAL_DISK_UUID" ]; then chk 11 backup-disk reco WARN "aucun disque de sauvegarde externe configuré (EXTERNAL_DISK_UUID)"
  else
    local dev; dev=$(blkid -U "$CFG_EXTERNAL_DISK_UUID" 2>/dev/null || true)
    if [ -z "$dev" ]; then chk 11 backup-disk reco FAIL "disque de sauvegarde absent (UUID=$CFG_EXTERNAL_DISK_UUID)"
    elif ! dss_backup_mounted; then chk 11 backup-disk reco FAIL "disque présent ($dev) mais NON monté sur $CFG_BACKUP_MOUNT"
    else
      local opts size used avail; opts=$(findmnt -no OPTIONS --target "$CFG_BACKUP_MOUNT")
      case ",$opts," in *,ro,*) chk 11 backup-disk reco FAIL "disque de sauvegarde monté en LECTURE SEULE (erreurs ? fsck)" ;;
        *) if (umask 077; : > "$(dss_path "$CFG_BACKUP_MOUNT")/.dss-write-test") 2>/dev/null; then rm -f "$(dss_path "$CFG_BACKUP_MOUNT")/.dss-write-test"; chk 11 backup-disk reco OK "$dev monté sur $CFG_BACKUP_MOUNT, inscriptible"
           else chk 11 backup-disk reco FAIL "écriture impossible sur $CFG_BACKUP_MOUNT"; fi ;; esac
      read -r size used avail pct <<< "$(df -BG -P "$CFG_BACKUP_MOUNT" | awk 'NR == 2 { gsub(/G/, ""); sub(/%/, "", $5); print $2, $3, $4, $5 }')"
      if [ "$pct" -ge "$CFG_DISK_CRIT_PCT" ]; then chk 11 backup-usage reco FAIL "disque de sauvegarde plein à $pct %"
      elif [ "$pct" -ge "$CFG_DISK_WARN_PCT" ]; then chk 11 backup-usage reco WARN "disque de sauvegarde plein à $pct %"
      else chk 11 backup-usage reco OK "${used} Go utilisés sur ${size} Go ($pct %)"; fi
      local need; need=$(dss_backup_needed_gb)
      [ "$need" -le "$size" ] && chk 11 backup-retention reco OK "rétention ${CFG_RETENTION_DAYS} j estimée à ${need} Go ≤ ${size} Go (à confirmer par mesure réelle)" \
        || chk 11 backup-retention reco WARN "rétention ${CFG_RETENTION_DAYS} j estimée à ${need} Go > ${size} Go : disque plus grand ou rétention plus courte"
      local id; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue
        [ "$(stat -c '%U %a' "$(dss_path "$CFG_BACKUP_MOUNT/$id")" 2>/dev/null)" = "$R_APP_USER 700" ] \
          && chk 11 "$id:backup-dir" reco OK "$CFG_BACKUP_MOUNT/$id ($R_APP_USER, 700)" || chk 11 "$id:backup-dir" reco WARN "$CFG_BACKUP_MOUNT/$id absent ou permissions incorrectes"
      done
    fi
    grep -qs "UUID=$CFG_EXTERNAL_DISK_UUID.*nofail" "$(dss_path /etc/fstab)" && chk 11 backup-fstab reco OK "montage par UUID, nofail (démarrage jamais bloqué)" || chk 11 backup-fstab reco WARN "montage par UUID absent de /etc/fstab ou sans nofail"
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
