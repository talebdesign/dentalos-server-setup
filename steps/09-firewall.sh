# Step 09 — host firewall (UFW). SOURCED. Generalises deploy/server/12-firewall-ufw.sh of DentalOS Local, WITHOUT
# its `ufw --force reset`: an existing firewall is never reset, its defaults never changed; only the missing
# rules of Server Setup are added (UFW skips existing ones), each commented « dss:… ».
#
# Rules: SSH (SSH_FROM: lan → rate-limited from LAN_SUBNETS, tailscale → tailscale0, any, or CIDR), the ports
# each registered application EXPOSEs (offset of its block, from the LAN subnets to the server's LAN address),
# Tailscale direct UDP 41641 from the LAN. Nothing else: PostgreSQL, Redis, Docker and every internal service
# stay on the loopback (checked: a non-loopback listener of such a port is a blocking failure).
# Rootless Docker publishes through a host process (rootlesskit), so UFW's INPUT rules DO filter it. The tailnet:
# tailscaled accepts tailscale0 traffic in its own chain before UFW — access through Tailscale is governed by the
# tailnet's ACL/grants (step 12), not by UFW.
# Enabling UFW (only when it was inactive): dedicated server, or FIREWALL_ENABLE_ON_SHARED=1 after review of the
# exposed services it would cut; automatic disable 10 minutes later unless `firewall confirm`.
# When: FIREWALL_ACTIVATION=after-acceptance (default, DentalOS Local STD-08) — step 09 only PREPARES the rules (UFW
# stays inactive) and the technician enables it after the applications' acceptance (`firewall enable`);
# during-setup — step 09 enables it right away (behaviour of 1.0.0-rc.4/rc.5).

# shellcheck shell=bash
step_09_title() { echo "Configuration du pare-feu"; }
DSS_UFW_UNIT=dentalos-ufw-rollback
DSS_NEVER_EXPOSED="5432 5433 6379 6380 2375 2376 3306 27017 11211 9200 8000"

dss_lan_iface() {
  [ -n "$CFG_LAN_INTERFACE" ] && { echo "$CFG_LAN_INTERFACE"; return; }
  ip -4 route show default 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
}
dss_lan_ip() {
  [ -n "$CFG_SERVER_LAN_IP" ] && { echo "$CFG_SERVER_LAN_IP"; return; }
  local i; i=$(dss_lan_iface); [ -n "$i" ] || return 0
  ip -4 -o addr show dev "$i" 2>/dev/null | awk '{ sub(/\/.*/, "", $4); print $4; exit }'
}
dss_lan_subnets() {
  [ -n "$CFG_LAN_SUBNETS" ] && { echo "${CFG_LAN_SUBNETS//,/ }"; return; }
  local i; i=$(dss_lan_iface); [ -n "$i" ] || return 0
  ip -4 -o route show dev "$i" scope link 2>/dev/null | awk '$1 ~ /\// { print $1 }' | head -n 1
}

# Desired rules, one per line: « ufw <args> » (args are ufw syntax, comments included).
dss_fw_rules() (
  local s n lanip; lanip=$(dss_lan_ip)
  for s in ${CFG_SSH_FROM//,/ }; do
    case "$s" in
      lan) for n in $(dss_lan_subnets); do echo "limit in from $n to any port $CFG_SSH_PORT proto tcp comment 'dss: SSH LAN'"; done ;;
      tailscale) echo "allow in on tailscale0 to any port $CFG_SSH_PORT proto tcp comment 'dss: SSH Tailscale'" ;;
      any) echo "limit in to any port $CFG_SSH_PORT proto tcp comment 'dss: SSH'" ;;
      *) echo "limit in from $s to any port $CFG_SSH_PORT proto tcp comment 'dss: SSH $s'" ;;
    esac
  done
  if [ "$CFG_TAILSCALE" = install ]; then for n in $(dss_lan_subnets); do echo "allow in from $n to any port 41641 proto udp comment 'dss: Tailscale direct LAN'"; done; fi
  local id e off proto scopes sc dst
  for id in $(dss_reg_ids); do
    dss_reg_load "$id" || continue
    for e in ${R_EXPOSE//,/ }; do
      [[ "$e" =~ ^([0-9]+)/(tcp|udp)(:(.*))?$ ]] || continue
      off=${BASH_REMATCH[1]}; proto=${BASH_REMATCH[2]}; scopes=${BASH_REMATCH[4]:-lan}
      for sc in ${scopes//+/ }; do
        case "$sc" in
          lan) dst=${R_BIND_ADDRESSES%%,*}; dst=${dst:-${lanip:-any}}
               for n in $(dss_lan_subnets); do echo "allow in from $n to $dst port $((R_PORT_BASE + off)) proto $proto comment 'dss:$id LAN'"; done ;;
          tailscale) echo "allow in on tailscale0 to any port $((R_PORT_BASE + off)) proto $proto comment 'dss:$id Tailscale'" ;;
        esac
      done
    done
  done
)

dss_other_firewall() { # another firewall manager would conflict with UFW
  systemctl is-active --quiet firewalld 2>/dev/null && { echo firewalld; return 0; }
  systemctl is-enabled --quiet nftables 2>/dev/null && [ -s "$(dss_path /etc/nftables.conf)" ] && grep -qE '^\s*(table|chain)' "$(dss_path /etc/nftables.conf)" && { echo "nftables (/etc/nftables.conf)"; return 0; }
  return 1
}

step_09_apply() {
  [ "$CFG_FIREWALL" = ufw ] || { say "FIREWALL=skip : pare-feu non géré par Server Setup"; return 0; }
  local other; if other=$(dss_other_firewall); then warn "pare-feu $other actif : UFW non touché (règles à reporter à la main)"; return 0; fi
  [ -n "$(dss_lan_subnets)" ] || warn "réseau LAN indéterminé (LAN_SUBNETS) : aucune règle LAN"
  local active=0; LC_ALL=C ufw status 2>/dev/null | grep -q '^Status: active' && active=1
  # IPv6 handled by UFW too (default deny applies to both families).
  grep -qs '^IPV6=yes' "$(dss_path /etc/default/ufw)" || warn "/etc/default/ufw : IPV6 n'est pas « yes » (IPv6 non filtré par UFW) — non modifié"

  # Desired rules computed ONCE; an unreadable registry stops here (a partial list would make rules look stale).
  local rules r rerr=0
  rules=$(dss_fw_rules) || die "registre illisible : aucune règle de pare-feu modifiée (dentalos-server-setup app list)"
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    if [ "$DSS_DRY_RUN" = 1 ]; then act "règle" ufw $r
    elif ! dss_ufw_rule "$r"; then rerr=1; warn "règle refusée par ufw : $r"; fi
  done <<< "$rules"
  dss_fw_remove_stale "$rerr" "$rules"

  if [ "$active" = 1 ]; then
    say "UFW déjà actif : règles ajoutées si absentes ; politique par défaut et règles d'autres origines inchangées"
    LC_ALL=C ufw status verbose 2>/dev/null | grep -q 'Default: deny (incoming)' || warn "UFW actif mais l'entrée n'est pas refusée par défaut (non modifié)"
    return 0
  fi
  if [ "$CFG_FIREWALL_ACTIVATION" = after-acceptance ]; then
    [ "$(dss_state_get firewall_confirm)" = done ] || dss_state_set firewall_confirm prepared
    say "règles préparées, UFW NON activé (activation après la recette des applications : sudo dentalos-server-setup firewall enable)"
    return 0
  fi
  dss_fw_enable "$rerr"
}

# Activation of UFW (inactive): `firewall enable` after the acceptance, or step 09 with FIREWALL_ACTIVATION=during-setup.
dss_fw_enable() { # [rule errors 0|1]
  local rerr=${1:-0}
  if dss_server_shared && [ "$CFG_FIREWALL_ENABLE_ON_SHARED" != 1 ]; then
    warn "serveur partagé et UFW inactif : activation NON faite (elle couperait des services d'autres applications). Revoir « dentalos-server-setup firewall plan », puis FIREWALL_ENABLE_ON_SHARED=1"
    return 0
  fi
  # Never enable without a proven SSH path: every rule added, sshd really listening on SSH_PORT, an SSH rule usable
  # now (LAN / any / CIDR, or tailscale0 up), and the source of the current SSH session covered.
  [ "$rerr" = 0 ] || die "au moins une règle n'a pas pu être ajoutée : pare-feu NON activé"
  local why; why=$(dss_fw_ssh_path) || die "pare-feu NON activé : $why"
  local cut; cut=$(dss_fw_uncovered)
  [ -z "$cut" ] || warn "services exposés NON couverts par les règles, qui deviendront injoignables hors boucle locale : $cut"
  if [ "$DSS_DRY_RUN" = 1 ]; then act "activer UFW (entrée refusée par défaut, sortie autorisée), désactivation automatique dans 10 min" true; return 0; fi
  [ "$CFG_FIREWALL_AUTO_CONFIRM" = 1 ] || dss_confirm "Activer le pare-feu UFW maintenant ?" || { warn "activation du pare-feu reportée (ni --yes, ni confirmation)"; return 0; }
  ufw default deny incoming >/dev/null; ufw default allow outgoing >/dev/null
  if [ "$CFG_FIREWALL_AUTO_CONFIRM" = 1 ]; then
    ufw --force enable; dss_state_set firewall_confirm done
    say "pare-feu activé, confirmé automatiquement (FIREWALL_AUTO_CONFIRM=1, serveur dédié ; console = accès de secours)"
    return 0
  fi
  systemctl stop "$DSS_UFW_UNIT.timer" 2>/dev/null || true
  systemctl reset-failed "$DSS_UFW_UNIT.timer" "$DSS_UFW_UNIT.service" 2>/dev/null || true
  systemd-run --quiet --unit="$DSS_UFW_UNIT" --on-active=10min /usr/sbin/ufw disable
  ufw --force enable
  dss_state_set firewall_confirm pending
  cat <<EOF

  Pare-feu ACTIVÉ. DÉSACTIVATION AUTOMATIQUE dans 10 minutes sauf confirmation.
  Tester maintenant, depuis un poste du LAN : nouvelle connexion SSH, accès HTTPS de chaque application.
  Puis : sudo dentalos-server-setup firewall confirm
EOF
}

# Rules written by Server Setup (comment « dss… ») that are no longer desired — e.g. the workshop network after the
# server moved to the clinic (LAN_SUBNETS changed), or an uninstalled application — are deleted, ONLY those, and
# only once every desired rule is in place and an SSH path is proven. Rules of any other origin are never touched.
# Canonical form for comparison: ufw drops « in » when no interface is named (`ufw show added` prints
# « limit from … » for « limit in from … »).
dss_fw_norm() { sed -E 's/^(allow|limit|deny|reject) in (from|to) /\1 \2 /; s/  +/ /g'; }
# SSH rules are NEVER removed automatically (whatever their printed form, e.g. « limit 22/tcp » for an any→any rule):
# a stale SSH rule is only reported, with the command to remove it by hand after a new connection has been tested.
dss_fw_remove_stale() { # <rule errors 0|1> <desired rules>
  local stale r want ssh_stale sshre="(port $CFG_SSH_PORT proto|^[a-z]+ (in )?$CFG_SSH_PORT/tcp|comment 'dss: SSH)"
  want=$(printf '%s\n' "$2" | dss_fw_norm)
  stale=$(ufw show added 2>/dev/null | sed -n "s/^ufw //p" | grep -E "comment 'dss[: ]" | while IFS= read -r r; do
    printf '%s\n' "$want" | grep -qxF -- "$(printf '%s\n' "$r" | dss_fw_norm)" || printf '%s\n' "$r"; done)
  [ -n "$stale" ] || return 0
  ssh_stale=$(printf '%s\n' "$stale" | grep -E "$sshre" || true)
  stale=$(printf '%s\n' "$stale" | grep -vE "$sshre" || true)
  [ -z "$ssh_stale" ] || warn "règle(s) SSH de Server Setup plus voulues, CONSERVÉES (jamais retirées automatiquement) ; après test d'une nouvelle connexion, les retirer à la main : $(printf '%s\n' "$ssh_stale" | sed 's/^/sudo ufw delete /' | paste -sd ';' -)"
  [ -n "$stale" ] || return 0
  if [ "$1" != 0 ] || ! dss_fw_ssh_path >/dev/null; then warn "règles Server Setup obsolètes conservées (accès SSH non prouvé avec les nouvelles règles) : $(printf '%s; ' $stale)"; return 0; fi
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    if [ "$DSS_DRY_RUN" = 1 ]; then act "retirer la règle obsolète" ufw delete $r
    else dss_ufw_rule "delete $r" || warn "retrait refusé par ufw : $r"; fi
  done <<< "$stale"
}

# One rule in ufw syntax (generated by dss_fw_rules from validated values only). 0 = added or already present.
dss_ufw_rule() {
  local out rc; out=$(eval "ufw $1" 2>&1); rc=$?
  printf '%s\n' "$out" | sed 's/^/  ufw: /'
  [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -qiE '^(ERROR|WARN)'
}

# dss_fw_ssh_path: 0 when an SSH path survives enabling UFW; otherwise prints why and returns 1.
dss_fw_ssh_path() {
  local port; port=$(dss_sshd -T 2>/dev/null | awk '$1 == "port" { print $2; exit }')
  [ "$port" = "$CFG_SSH_PORT" ] || { echo "sshd écoute sur le port ${port:-?}, SSH_PORT=$CFG_SSH_PORT"; return 1; }
  local rules lan=0 ts=0
  rules=$(dss_fw_rules) || { echo "registre illisible"; return 1; }
  rules=$(printf '%s\n' "$rules" | grep "port $CFG_SSH_PORT proto tcp comment 'dss: SSH")
  printf '%s\n' "$rules" | grep -qE '^(limit|allow) in (from|to any)' && lan=1
  printf '%s\n' "$rules" | grep -q 'on tailscale0' && ip link show tailscale0 2>/dev/null | grep -qE 'state (UP|UNKNOWN)' && ts=1
  [ "$lan" = 1 ] || [ "$ts" = 1 ] || { echo "aucune règle SSH utilisable maintenant (LAN_SUBNETS vide ? Tailscale non connecté ?)"; return 1; }
  local src; src=$(dss_session_source)
  if [ -n "$src" ] && valid_cidr "$src"; then
    case "$src" in 127.*) return 0 ;; 100.*) [ "$ts" = 1 ] && return 0 ;; esac
    case " ${CFG_SSH_FROM//,/ } " in *" any "*) return 0 ;; esac
    local n; for n in $(dss_lan_subnets); do valid_cidr "$n" && cidr_overlap "$src/32" "$n" && return 0; done
    for n in ${CFG_SSH_FROM//,/ }; do valid_cidr "$n" && [[ "$n" == */* ]] && cidr_overlap "$src/32" "$n" && return 0; done
    echo "la session SSH en cours ($src) ne serait couverte par aucune règle"; return 1
  fi
  return 0
}

# Source address of the SSH session that launched the tool. sudo resets the environment (SSH_CLIENT is gone), so the
# variable is also looked for in the environment of the ancestor processes (readable by root), then in « who -m ».
dss_session_source() {
  local v=${SSH_CLIENT:-} pid=$$ i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -n "$v" ] && break
    pid=$(awk '/^PPid:/ { print $2 }' "/proc/$pid/status" 2>/dev/null)
    [ -n "$pid" ] && [ "$pid" -gt 1 ] || break
    v=$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^SSH_CLIENT=//p' | head -n 1)
  done
  [ -n "$v" ] || v=$(who -m 2>/dev/null | sed -n 's/.*(\([0-9.]*\)).*/\1/p')
  printf '%s' "${v%% *}"
}

# Exposed (non-loopback) TCP listeners whose port is not allowed by a desired rule.
dss_fw_uncovered() {
  local allowed=" $CFG_SSH_PORT " r p out=""
  while IFS= read -r r; do p=$(printf '%s' "$r" | sed -nE 's/.* port ([0-9]+) proto.*/\1/p'); [ -n "$p" ] && allowed+="$p "; done < <(dss_fw_rules)
  while read -r proto addr port uid proc; do
    [ "$proto" = tcp ] || continue
    case "$addr" in 127.* | ::1 | 100.* | fd7a:115c:a1e0:*) continue ;; esac
    case "$allowed" in *" $port "*) continue ;; esac
    out+="$port/$proc "
  done < <(dss_listeners)
  printf '%s' "$out" | tr ' ' '\n' | sort -u | tr '\n' ' '
}

dss_fw_plan() {
  echo "Règles souhaitées (ufw) :"; dss_fw_rules | sed 's/^/  ufw /'
  echo; echo "État actuel :"; LC_ALL=C ufw status verbose 2>/dev/null | sed 's/^/  /'
  echo; echo "Services exposés hors boucle locale non couverts : $(dss_fw_uncovered)"
  dss_server_shared && echo "Serveur PARTAGÉ : activation seulement avec FIREWALL_ENABLE_ON_SHARED=1."
  [ "$CFG_FIREWALL_ACTIVATION" != after-acceptance ] || echo "Activation après la recette des applications : sudo dentalos-server-setup firewall enable"
  return 0
}
dss_fw_enable_cmd() { # firewall enable: after the acceptance of the applications (STD-08)
  [ "$CFG_FIREWALL" = ufw ] || die "FIREWALL=skip : pare-feu non géré par Server Setup"
  local other; if other=$(dss_other_firewall); then die "pare-feu $other actif : UFW non activé"; fi
  LC_ALL=C ufw status 2>/dev/null | grep -q '^Status: active' && { say "UFW déjà actif : rien à activer (règles : étape 09)"; return 0; }
  local rules r rerr=0
  rules=$(dss_fw_rules) || die "registre illisible : pare-feu non activé"
  while IFS= read -r r; do
    [ -n "$r" ] || continue
    if [ "$DSS_DRY_RUN" = 1 ]; then act "règle" ufw $r
    elif ! dss_ufw_rule "$r"; then rerr=1; warn "règle refusée par ufw : $r"; fi
  done <<< "$rules"
  dss_fw_enable "$rerr" || return $?
  [ "$DSS_DRY_RUN" = 1 ] || LC_ALL=C ufw status 2>/dev/null | grep -q '^Status: active' || { warn "UFW toujours inactif (voir ci-dessus)"; return "$EX_HUMAN"; }
}
dss_fw_confirm() {
  LC_ALL=C ufw status 2>/dev/null | grep -q '^Status: active' || { dss_state_set firewall_confirm rolled-back; die "UFW est inactif (désactivation automatique déjà faite ?) : rien à confirmer — relancer « firewall enable »"; }
  systemctl stop "$DSS_UFW_UNIT.timer" 2>/dev/null && say "désactivation automatique du pare-feu annulée" || say "aucune désactivation en attente"
  dss_state_set firewall_confirm done
}
dss_fw_rollback() { act "désactiver UFW (règles conservées)" ufw disable; systemctl stop "$DSS_UFW_UNIT.timer" 2>/dev/null || true; dss_state_set firewall_confirm rolled-back; }

step_09_check() {
  [ "$CFG_FIREWALL" = ufw ] || { chk 09 firewall info SKIP "pare-feu non géré (FIREWALL=skip)"; dss_exposure_check; return 0; }
  local st; st=$(LC_ALL=C ufw status verbose 2>/dev/null)
  if printf '%s\n' "$st" | grep -q '^Status: active'; then
    chk 09 ufw-active reco OK "UFW actif"
    printf '%s\n' "$st" | grep -q 'deny (incoming)' && chk 09 ufw-default reco OK "entrées refusées par défaut" || chk 09 ufw-default reco WARN "entrées non refusées par défaut"
    # Effective rules, in the kernel (not only in UFW's files).
    local live; live=$( { iptables -S ufw-user-input 2>/dev/null; ip6tables -S ufw6-user-input 2>/dev/null; iptables -S ufw-user-limit-accept 2>/dev/null; } )
    local miss="" r p rules
    if ! rules=$(dss_fw_rules); then chk 09 ufw-effective block FAIL "registre illisible : règles attendues inconnues (dentalos-server-setup app list)"
    else
    while IFS= read -r r; do
      p=$(printf '%s' "$r" | sed -nE 's/.* port ([0-9]+) proto.*/\1/p'); [ -n "$p" ] || continue
      printf '%s\n' "$live" | grep -qE -- "--dport $p( |$)" || miss+=" $p"
    done <<< "$rules"
    [ -z "$miss" ] && chk 09 ufw-effective block OK "règles effectives présentes dans le noyau" || chk 09 ufw-effective block FAIL "règles absentes du noyau pour les ports :$miss"
    fi
    grep -qs '^IPV6=yes' "$(dss_path /etc/default/ufw)" && chk 09 ufw-ipv6 reco OK "IPv6 filtré" || chk 09 ufw-ipv6 reco WARN "IPv6 non filtré par UFW"
  else
    if dss_server_shared; then chk 09 ufw-active reco WARN "UFW inactif (serveur partagé : activation à décider, voir firewall plan)"
    elif [ "$CFG_FIREWALL_ACTIVATION" = after-acceptance ] && [ "$(dss_state_get firewall_confirm)" = prepared ]; then
      chk 09 ufw-active reco WARN "UFW préparé, non activé : à activer après la recette des applications (firewall enable)"
    else chk 09 ufw-active reco FAIL "UFW inactif"; fi
  fi
  case "$(dss_state_get firewall_confirm)" in pending) systemctl is-active --quiet "$DSS_UFW_UNIT.timer" 2>/dev/null \
    && chk 09 firewall-confirm reco WARN "pare-feu NON confirmé : désactivation automatique armée (firewall confirm)" \
    || chk 09 firewall-confirm reco WARN "pare-feu non confirmé : désactivé automatiquement" ;; esac
  dss_exposure_check
}

# Internal services must never listen beyond the loopback; system-Docker published ports bypass UFW.
dss_exposure_check() {
  local bad="" dp="" proto addr port uid proc
  while read -r proto addr port uid proc; do
    case "$addr" in 127.* | ::1) continue ;; esac
    case " $DSS_NEVER_EXPOSED " in *" $port "*) bad+="$port($proc@$addr) " ;; esac
    [ "$proc" = docker-proxy ] && dp+="$port@$addr "
  done < <(dss_listeners)
  [ -z "$bad" ] && chk 09 internal-services block OK "PostgreSQL, Redis, Docker et services internes non exposés" \
    || chk 09 internal-services block FAIL "services internes exposés hors boucle locale : $bad"
  [ -z "$dp" ] || chk 09 system-docker-ports reco WARN "ports publiés par le Docker SYSTÈME (contournent UFW) : $dp"
  [ -d "$(dss_path /etc/dentalos-server)" ] && chk 09 router-ports info INFO "aucun port de routeur ouvert par Server Setup (accès distant : Tailscale)"
  return 0
}
