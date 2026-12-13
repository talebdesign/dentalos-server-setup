# Step 01 — hardware and platform (READ-ONLY). SOURCED.
# Blocking: x86_64, x86-64-v2 instructions (NumPy 2 / onnxruntime of Cephalus), 2 cores, 4 GiB RAM, 40 GiB
# free on /, cgroup v2, user namespaces, Ubuntu (24.04 validated). Everything else of the commercial reference
# (Core i5, 16 GiB, SSD 512 GB, external SSD 1 TB, Gigabit Ethernet, UPS) is a RECOMMENDATION: a server is never
# declared incompatible only because it differs from the reference.

# shellcheck shell=bash
step_01_title() { echo "Vérification du matériel"; }
step_01_apply() { :; }  # read-only step

dss_cpu_flags() { grep -m1 '^flags' "$(dss_path /proc/cpuinfo)" 2>/dev/null | cut -d: -f2; }
dss_sum_app_memory_gib() ( # sum of MEMORY_MAX of the registered applications, in GiB (integer)
  local id t=0 m; for id in $(dss_reg_ids); do dss_reg_load "$id" || continue; m=$R_MEMORY_MAX
    case "$m" in *T) t=$((t + ${m%T} * 1024)) ;; *G) t=$((t + ${m%G})) ;; *M) t=$((t + (${m%M} + 1023) / 1024)) ;; esac
  done; echo "$t"
)

step_01_check() {
  local arch model cores flags missing f mem_kib avail_kib mem_gib need os_id os_ver kern

  arch=$(uname -m)
  if [ "$arch" = x86_64 ]; then chk 01 cpu-arch block OK "x86_64"; else chk 01 cpu-arch block FAIL "$arch : x86_64 exigé (images amd64)"; fi

  model=$(grep -m1 '^model name' "$(dss_path /proc/cpuinfo)" 2>/dev/null | cut -d: -f2 | sed 's/^ *//')
  cores=$(num "$(grep -c '^processor' "$(dss_path /proc/cpuinfo)" 2>/dev/null)")
  chk 01 cpu-model info INFO "${model:-inconnu}"
  if [ "$cores" -ge 4 ]; then chk 01 cpu-cores reco OK "$cores processeurs logiques"
  elif [ "$cores" -ge 2 ]; then chk 01 cpu-cores reco WARN "$cores processeurs logiques (4 conseillés, Core i5 de référence)"
  else chk 01 cpu-cores block FAIL "$cores processeur (2 au minimum)"; fi

  flags=" $(dss_cpu_flags) "
  missing=""; for f in sse4_1 sse4_2 ssse3 popcnt cx16; do case "$flags" in *" $f "*) ;; *) missing+=" $f" ;; esac; done
  if [ -z "$missing" ]; then chk 01 cpu-x86-64-v2 block OK "instructions x86-64-v2 présentes (Cephalus : NumPy 2, onnxruntime)"
  else chk 01 cpu-x86-64-v2 block FAIL "instructions absentes :$missing (Cephalus ne peut pas fonctionner)"; fi
  missing=""; for f in avx avx2 fma; do case "$flags" in *" $f "*) ;; *) missing+=" $f" ;; esac; done
  if [ -z "$missing" ]; then chk 01 cpu-avx2 reco OK "AVX/AVX2/FMA présents (inférence Cephalus rapide)"
  else chk 01 cpu-avx2 reco WARN "absents :$missing (Cephalus plus lent)"; fi

  mem_kib=$(num "$(dss_meminfo_kib MemTotal)"); mem_gib=$(( (mem_kib + 524288) / 1048576 ))
  avail_kib=$(num "$(dss_meminfo_kib MemAvailable)")
  # Firmware and kernel reserve part of the RAM: a « 4 GB » machine shows about 3.8 GiB, a « 16 GB » one about
  # 15.5 GiB. Thresholds are set on what the kernel actually exposes; messages show the measured value (1 decimal).
  local mem_txt; mem_txt=$(awk -v k="$mem_kib" 'BEGIN { printf "%.1f", k / 1048576 }')
  if [ "$mem_kib" -ge $((15 * 1048576)) ]; then chk 01 ram reco OK "$mem_txt Gio visibles"
  elif [ "$mem_kib" -ge $((7 * 1048576 / 2)) ]; then chk 01 ram reco WARN "$mem_txt Gio visibles (16 Go de référence ; 8 Go pour une instance DentalOS, dont le préflight exige 4 Gio visibles)"
  else chk 01 ram block FAIL "$mem_txt Gio visibles (minimum : machine de 4 Go, soit 3,5 Gio visibles)"; fi
  chk 01 ram-available info INFO "$((avail_kib / 1024)) Mio disponibles"
  need=$(dss_sum_app_memory_gib)
  if [ "$need" -gt 0 ]; then
    if [ $((need + 2)) -le "$mem_gib" ]; then chk 01 ram-budget reco OK "plafonds des applications : ${need} Gio + 2 Gio système ≤ ${mem_gib} Gio"
    else chk 01 ram-budget reco WARN "plafonds des applications : ${need} Gio + 2 Gio système > ${mem_gib} Gio (surréservation : réduire MEMORY_MAX ou ajouter de la mémoire)"; fi
  fi

  # Where the space is needed: EVERYTHING of an application (rootless Docker images and volumes — including the
  # Updater's U6 restore points, which are Docker volumes —, data, AI models, local backups) lives under the
  # account's HOME (/home by default; DentalOS refuses folders outside $HOME). So the data check measures the file
  # system hosting the homes, plus the free space of its LVM volume group (lvextend online); / only needs room for
  # the system. The disk size is the PHYSICAL disk's (lsblk), not one file system's.
  local root_free root_size root_dev rota home_fs home_free home_size vg_free=0 vg="" pk
  read -r root_size root_free <<< "$(df -Pk / 2>/dev/null | awk 'NR == 2 { print $2, $4 }')"
  root_size=$(num "$root_size"); root_free=$(num "$root_free")
  if [ "$root_free" -ge $((10 * 1048576)) ]; then chk 01 disk-system-free reco OK "$((root_free / 1048576)) Gio libres sur / (système)"
  elif [ "$root_free" -ge $((5 * 1048576)) ]; then chk 01 disk-system-free reco WARN "$((root_free / 1048576)) Gio libres sur / (10 conseillés : paquets, journaux)"
  else chk 01 disk-system-free block FAIL "$((root_free / 1048576)) Gio libres sur / (5 au minimum)"; fi
  home_fs=$(df -P /home 2>/dev/null | awk 'NR == 2 { print $6 }')
  read -r home_size home_free <<< "$(df -Pk /home 2>/dev/null | awk 'NR == 2 { print $2, $4 }')"
  home_size=$(num "$home_size"); home_free=$(num "$home_free")
  local hdev; hdev=$(findmnt -no SOURCE --target /home 2>/dev/null | sed 's/\[.*//')
  if have lvs && [ -n "$hdev" ]; then
    vg=$(lvs --noheadings -o vg_name "$hdev" 2>/dev/null | xargs)
    [ -z "$vg" ] || vg_free=$(num "$(vgs --noheadings --units k --nosuffix -o vg_free "$vg" 2>/dev/null | xargs | cut -d. -f1)")
  fi
  local avail=$((home_free + vg_free)) detail
  detail="$((home_free / 1048576)) Gio libres sur ${home_fs:-/home} (comptes applicatifs : images, volumes, instantanés de mise à jour, données)"
  [ "$vg_free" -eq 0 ] || detail+=" + $((vg_free / 1048576)) Gio libres dans le groupe LVM $vg"
  if [ "$avail" -ge $((100 * 1048576)) ]; then chk 01 disk-data-free reco OK "$detail"
  elif [ "$avail" -ge $((40 * 1048576)) ]; then chk 01 disk-data-free reco WARN "$detail (100 Gio conseillés)"
  else chk 01 disk-data-free block FAIL "$detail (40 Gio au minimum)"; fi
  [ "$home_free" -ge $((40 * 1048576)) ] || [ "$avail" -lt $((40 * 1048576)) ] || chk 01 disk-data-lvextend info INFO "agrandir ${home_fs:-/home} à chaud si besoin : lvextend -r -L +<taille> <volume de /home>"
  # Physical disk(s) under / and /home (through LVM, LUKS, RAID).
  root_dev=$(findmnt -no SOURCE / 2>/dev/null | sed 's/\[.*//')
  pk=$( { lsblk -nsro NAME,TYPE "$root_dev"; [ -z "$hdev" ] || lsblk -nsro NAME,TYPE "$hdev"; } 2>/dev/null | awk '$2 == "disk" { print $1 }' | sort -u | head -n 1)
  [ -n "$pk" ] || pk=$(basename "$root_dev")
  rota=$(lsblk -dno ROTA "/dev/$pk" 2>/dev/null | tr -d ' ')
  case "$rota" in 0) chk 01 disk-internal-ssd reco OK "disque système non rotatif (SSD) : /dev/$pk" ;;
    1) chk 01 disk-internal-ssd reco WARN "disque système rotatif (/dev/$pk) : SSD de référence" ;;
    *) chk 01 disk-internal-ssd info INFO "type du disque système non déterminé (${root_dev:-?})" ;; esac
  local disk_b; disk_b=$(num "$(lsblk -dbno SIZE "/dev/$pk" 2>/dev/null | xargs)")
  if [ "$disk_b" -gt 0 ]; then
    if [ "$disk_b" -ge 400000000000 ]; then chk 01 disk-internal-size reco OK "disque interne /dev/$pk : $((disk_b / 1000000000)) Go"
    else chk 01 disk-internal-size reco WARN "disque interne /dev/$pk : $((disk_b / 1000000000)) Go (SSD 512 Go de référence)"; fi
  fi

  # SMART (when smartctl is present: installed at step 03; first run may not have it yet).
  if have smartctl && [ -n "$pk" ]; then
    local h; h=$(smartctl -H "/dev/$pk" 2>/dev/null | grep -Ei 'overall-health|SMART Health Status' | head -n 1 | sed 's/.*: *//')
    case "$h" in PASSED | OK) chk 01 disk-smart reco OK "SMART /dev/$pk : $h" ;;
      '') chk 01 disk-smart info INFO "SMART /dev/$pk non accessible (contrôleur, machine virtuelle)" ;;
      *) chk 01 disk-smart reco FAIL "SMART /dev/$pk : $h (remplacer le disque avant livraison)" ;; esac
  else chk 01 disk-smart info SKIP "smartctl absent (installé à l'étape 03)"; fi

  # External disks (USB) — the backup SSD.
  local ext; ext=$(lsblk -dno NAME,TRAN,SIZE,MODEL 2>/dev/null | awk '$2 == "usb" { $2 = ""; print }' | paste -sd ';' -)
  if [ -n "$ext" ]; then chk 01 disk-external reco OK "disque(s) USB : $ext"
  else chk 01 disk-external reco WARN "aucun disque externe USB détecté (SSD 1 To de sauvegarde de référence)"; fi
  local usb; usb=$(ls "$(dss_path /sys/bus/usb/devices)" 2>/dev/null | grep -c '^usb[0-9]' || true)
  chk 01 usb-buses info INFO "${usb:-0} contrôleur(s) USB"

  # Network interfaces (physical) and link speed.
  local nic spd lst="" gig=0
  for nic in $(ls "$(dss_path /sys/class/net)" 2>/dev/null); do
    [ -e "$(dss_path "/sys/class/net/$nic/device")" ] || continue
    spd=$(cat "$(dss_path "/sys/class/net/$nic/speed")" 2>/dev/null || echo "?"); [ "$spd" = -1 ] && spd="?"
    lst+="$nic:${spd}Mb/s "; [ "$(num "$spd")" -ge 1000 ] && gig=1
  done
  if [ -z "$lst" ]; then chk 01 nic block FAIL "aucune interface réseau physique"
  elif [ "$gig" = 1 ]; then chk 01 nic reco OK "$lst"
  else chk 01 nic reco WARN "$lst(Ethernet Gigabit de référence ; vitesse inconnue = câble débranché ?)"; fi

  # Temperatures (when exposed).
  local tmax=0 t z
  for z in "$(dss_path /sys/class/thermal)"/thermal_zone*/temp; do [ -f "$z" ] || continue; t=$(( $(num "$(cat "$z" 2>/dev/null)") / 1000 )); [ "$t" -gt "$tmax" ] && tmax=$t; done
  if [ "$tmax" -eq 0 ]; then chk 01 temperature info SKIP "températures non exposées"
  elif [ "$tmax" -lt 80 ]; then chk 01 temperature reco OK "max ${tmax} °C"
  else chk 01 temperature reco WARN "max ${tmax} °C (ventilation, poussière)"; fi

  if [ -d "$(dss_path /sys/firmware/efi)" ]; then chk 01 uefi reco OK "démarrage UEFI"
  else chk 01 uefi reco WARN "démarrage BIOS hérité (UEFI conseillé ; fonctionne)"; fi

  os_id=$(dss_os_field ID); os_ver=$(dss_os_field VERSION_ID)
  if [ "$os_id" = ubuntu ] && [ "$os_ver" = 24.04 ]; then chk 01 os block OK "Ubuntu 24.04 LTS"
  elif [ "$os_id" = ubuntu ]; then chk 01 os block FAIL "Ubuntu $os_ver : seule la 24.04 LTS est prise en charge en V1"
  else chk 01 os block FAIL "${os_id:-inconnu} ${os_ver} : Ubuntu Server 24.04 LTS exigé"; fi
  kern=$(uname -r); chk 01 kernel info INFO "noyau $kern"

  # Kernel features for rootless Docker.
  if [ -f "$(dss_path /sys/fs/cgroup/cgroup.controllers)" ]; then chk 01 cgroup-v2 block OK "cgroup v2 ($(tr '\n' ' ' < "$(dss_path /sys/fs/cgroup/cgroup.controllers)"))"
  else chk 01 cgroup-v2 block FAIL "cgroup v2 absent (plafonds de ressources par application impossibles)"; fi
  local mun; mun=$(num "$(cat "$(dss_path /proc/sys/user/max_user_namespaces)" 2>/dev/null)")
  if [ "$mun" -gt 0 ]; then chk 01 userns block OK "espaces de noms utilisateur : $mun"
  else chk 01 userns block FAIL "user.max_user_namespaces=0 (Docker rootless impossible)"; fi
  if grep -q '^nf_tables ' "$(dss_path /proc/modules)" 2>/dev/null || modinfo nf_tables >/dev/null 2>&1; then chk 01 nf_tables block OK "module nf_tables disponible"
  else chk 01 nf_tables block FAIL "module nf_tables indisponible (Docker rootless)"; fi
  if grep -qw overlay "$(dss_path /proc/filesystems)" 2>/dev/null || modinfo overlay >/dev/null 2>&1; then chk 01 overlayfs reco OK "overlayfs disponible"
  else chk 01 overlayfs reco WARN "overlayfs indisponible (pilote de stockage plus lent)"; fi

  # Virtualisation: fine for labs, noted for production.
  local virt; virt=$(systemd-detect-virt 2>/dev/null || echo none)
  [ "$virt" = none ] && chk 01 virtualization info INFO "machine physique" || chk 01 virtualization info INFO "virtualisé : $virt"

  dss_network_check
  dss_existing_inventory
}

# Network: route, DNS, outbound access to the sources Server Setup installs from. Not blocking for a diagnostic
# (an offline server can still be audited); the steps that download (02, 03, 04, 12) fail cleanly without it.
dss_network_check() {
  local gw dns h bad="" url code reach=""
  gw=$(ip -4 route show default 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i == "via") { print $(i + 1); exit } }')
  if [ -n "$gw" ]; then chk 01 net-default-route reco OK "passerelle $gw (interface $(dss_lan_iface))"
  else chk 01 net-default-route reco FAIL "aucune route par défaut : pas d'accès Internet (téléchargements impossibles)"; fi
  dns=$(resolvectl dns 2>/dev/null | awk -F': ' 'NF > 1 && $2 != "" { print $2 }' | tr '\n' ' ' | xargs)
  [ -n "$dns" ] || dns=$(awk '$1 == "nameserver" { printf "%s ", $2 }' "$(dss_path /etc/resolv.conf)" 2>/dev/null | xargs)
  chk 01 net-dns-servers info INFO "serveurs DNS : ${dns:-aucun}"
  for h in github.com archive.ubuntu.com download.docker.com pkgs.tailscale.com; do getent hosts "$h" >/dev/null 2>&1 || bad+=" $h"; done
  if [ -z "$bad" ]; then chk 01 net-dns reco OK "résolution DNS des sources (GitHub, Ubuntu, Docker, Tailscale)"
  else chk 01 net-dns reco FAIL "noms non résolus :$bad (DNS du réseau ?)"; fi
  for url in https://github.com https://download.docker.com https://pkgs.tailscale.com http://archive.ubuntu.com/ubuntu/; do
    code=$(curl -s -o /dev/null -I --connect-timeout 5 --max-time 8 -w '%{http_code}' "$url" 2>/dev/null || true)
    case "$code" in 2?? | 3?? | 401 | 403 | 405) ;; *) reach+=" ${url#*://}" ;; esac
  done
  [ -z "$CFG_HTTPS_PROXY" ] || chk 01 net-proxy info INFO "proxy sortant : $CFG_HTTPS_PROXY (sauf $(dss_proxy_no))"
  if [ -z "$reach" ]; then chk 01 net-internet reco OK "accès sortant HTTPS aux sources officielles$([ -n "$CFG_HTTPS_PROXY" ] && echo ' (par le proxy)')"
  else chk 01 net-internet reco FAIL "injoignables :$reach (pare-feu du site, proxy ?) — étapes 02/03/04/12 impossibles"; fi
}

# What is already on the server (read-only): nothing is ever changed because of it, but every later step respects it.
dss_existing_inventory() {
  local x
  x=$(dss_human_users | tr '\n' ' '); chk 01 existing-accounts info INFO "comptes (uid ≥ 1000) : ${x:-aucun}"
  if systemctl is-active --quiet ssh.service 2>/dev/null; then x="ssh.service actif"
  elif systemctl is-active --quiet ssh.socket 2>/dev/null; then x="ssh.socket actif (démarrage à la demande)"
  else x="aucun service SSH actif"; fi
  chk 01 existing-ssh info INFO "$x"
  if systemctl is-active --quiet docker.service 2>/dev/null; then chk 01 existing-docker info INFO "Docker SYSTÈME actif (préservé, jamais modifié)"
  elif dss_pkg_installed docker.io; then chk 01 existing-docker info INFO "paquet docker.io (Ubuntu) installé : l'étape 04 refusera d'installer Docker officiel"
  else chk 01 existing-docker info INFO "aucun Docker système actif"; fi
  x=$(dss_unmanaged_envs | awk '{ printf "%s ", $1 }'); [ -z "$x" ] || chk 01 existing-environments info INFO "environnements non gérés détectés (jamais modifiés) : $x"
  x=$(LC_ALL=C ufw status 2>/dev/null | head -n 1); chk 01 existing-firewall info INFO "UFW : ${x#Status: }$(systemctl is-active --quiet firewalld 2>/dev/null && echo ' ; firewalld actif')"
  if have tailscale; then chk 01 existing-tailscale info INFO "Tailscale : $(tailscale status --json 2>/dev/null | grep -o '"BackendState": *"[A-Za-z]*"' | cut -d'"' -f4 || echo installé) (configuration existante jamais réinitialisée)"
  else chk 01 existing-tailscale info INFO "Tailscale non installé"; fi
  if have vgs && [ -n "$(vgs --noheadings 2>/dev/null)" ]; then chk 01 existing-lvm info INFO "LVM : $(vgs --noheadings -o vg_name,vg_size,vg_free --units g 2>/dev/null | xargs)"
  else chk 01 existing-lvm info INFO "pas de LVM"; fi
}

# Manual checklist (printed by `dentalos-server-setup checklist` and in the technician guide).
step_01_manual_checklist() {
  cat <<'EOF'
Liste de contrôle MANUELLE (à cocher par le technicien, non vérifiable par logiciel) :
  [ ] BIOS/UEFI : « Restore on AC Power Loss » = Power On (redémarrage seul après coupure)
  [ ] BIOS/UEFI : virtualisation (VT-x) activée ; Secure Boot conforme à la politique du cabinet
  [ ] BIOS/UEFI : mot de passe administrateur du BIOS défini et remis au propriétaire (pas dans ce dossier)
  [ ] BIOS/UEFI : démarrage sur le SSD interne en premier ; démarrage USB désactivé après installation
  [ ] Onduleur branché, autonomie mesurée (≥ 10 min), serveur et box sur l'onduleur
  [ ] Onduleur : liaison USB/réseau vers le serveur si arrêt propre prévu (NUT, hors V1)
  [ ] Test de coupure secteur réelle (fenêtre autorisée) : le serveur redémarre seul, applications revenues
  [ ] SSD externe de sauvegarde étiqueté (numéro de série noté), câble court, port USB 3 arrière
  [ ] Câble Ethernet Gigabit vers la box ; réservation DHCP de l'adresse LAN faite dans la box (par le propriétaire)
  [ ] Ventilation dégagée ; emplacement sec, hors de portée du public
EOF
}
