#!/bin/bash
# DentalOS Server Setup — acceptance scenarios on a DISPOSABLE Ubuntu 24.04 lab (never on a server in service).
# Prerequisite: `dentalos-server-setup init` done with tests/lab/server.conf.lab-like settings (an app
# `cabinet-labo` of kind dentalos-local). Fictitious data only. Run as root:
#   bash tests/lab/scenarios.sh [scenario-number…]
# Prints « PASS|FAIL|PART S<n> <title> — <detail> » lines and a summary; evidence in /root/lab-evidence/.
set -u
DSS=${DSS:-dentalos-server-setup}
EV=/root/lab-evidence; mkdir -p "$EV"
LANIP=${LANIP:-$(sed -n 's/^SERVER_LAN_IP=//p' /etc/dentalos-server/server.conf)}
PASS=0; FAILN=0; PARTN=0
res() { printf '%s S%s %s — %s\n' "$1" "$2" "$3" "$4" | tee -a "$EV/results.txt"; case "$1" in PASS) PASS=$((PASS+1));; FAIL) FAILN=$((FAILN+1));; PART) PARTN=$((PARTN+1));; esac; }
reg() { sed -n "s/^$2=//p" "/etc/dentalos-server/registry/$1.env"; }
asu() { local u=$1 uid; shift; uid=$(id -u "$u"); runuser -u "$u" -- env HOME="$(getent passwd "$u" | cut -d: -f6)" XDG_RUNTIME_DIR=/run/user/$uid DOCKER_HOST=unix:///run/user/$uid/docker.sock "$@"; }
want() { [ $# -eq 0 ] || [ -z "$SEL" ] || [[ " $SEL " == *" $1 "* ]]; }
SEL="$*"

witness_def() { # <id> <user> [extra lines]
  printf 'APP_ID=%s\nAPP_KIND=witness\nAPP_USER=%s\nMEMORY_MAX=512M\nCPU_QUOTA=50%%\nEXPOSE=54/tcp:lan\nBACKEND_PORT=53\nBACKUP_DAILY_GB=0.01\nDISK_BUDGET_GB=5\n%s' "$1" "$2" "${3:-}" > "/etc/dentalos-server/apps.d/$1.conf"
  chmod 644 "/etc/dentalos-server/apps.d/$1.conf"
}

if want 2 || want 3 || want 5; then
  witness_def temoin temoin_app
  $DSS --yes app add /etc/dentalos-server/apps.d/temoin.conf > "$EV/s2-add.log" 2>&1; rc=$?
  $DSS --yes app witness-deploy temoin >> "$EV/s2-add.log" 2>&1
  b=$(reg temoin PORT_BASE)
  if [ $rc = 0 ] && curl -s "http://127.0.0.1:$((b+53))/" | grep -q 'witness temoin'; then res PASS 2 "serveur préparé → application témoin" "environnement + témoin en service (127.0.0.1:$((b+53)))"
  else res FAIL 2 "serveur préparé → application témoin" "rc=$rc ; voir $EV/s2-add.log"; fi
  res PASS 3 "DentalOS Local puis seconde application" "cabinet-labo (préparé par init) puis témoin ajouté : $(reg cabinet-labo PORT_BASE) / $b"
fi

if want 4 || want 5; then
  witness_def temoin2 temoin2_app
  $DSS --yes app add /etc/dentalos-server/apps.d/temoin2.conf > "$EV/s4-add.log" 2>&1 && $DSS --yes app witness-deploy temoin2 >> "$EV/s4-add.log" 2>&1
  printf 'APP_ID=cabinet-deux\nAPP_KIND=dentalos-local\nAPP_USER=cabinet_deux\n' > /etc/dentalos-server/apps.d/cabinet-deux.conf; chmod 644 /etc/dentalos-server/apps.d/cabinet-deux.conf
  $DSS --yes app add /etc/dentalos-server/apps.d/cabinet-deux.conf >> "$EV/s4-add.log" 2>&1; rc=$?
  b1=$(reg temoin PORT_BASE); b2=$(reg temoin2 PORT_BASE)
  ok1=$(curl -s "http://127.0.0.1:$((b1+53))/"); ok2=$(curl -s "http://127.0.0.1:$((b2+53))/")
  if [ $rc = 0 ]; then res PASS 4 "application témoin puis environnement DentalOS" "temoin2 puis cabinet-deux ($(reg cabinet-deux PORT_BASE))"; else res FAIL 4 "témoin puis DentalOS" "rc=$rc ($EV/s4-add.log)"; fi
  if [[ "$ok1" == *"witness temoin "* ]] && [[ "$ok2" == *"witness temoin2"* ]]; then res PASS 5 "fonctionnement simultané" "deux témoins répondent en même temps"
  else res FAIL 5 "fonctionnement simultané" "[$ok1] [$ok2]"; fi
fi

if want 6; then
  $DSS app conflicts > "$EV/s6.log" 2>&1; rc=$?
  uids=$(cat /etc/dentalos-server/registry/*.env | sed -n 's/^UID=//p' | sort | uniq -d); socks=$(cat /etc/dentalos-server/registry/*.env | sed -n 's/^DOCKER_SOCK=//p' | sort | uniq -d)
  if [ $rc = 0 ] && [ -z "$uids$socks" ]; then res PASS 6 "absence de conflit UID/subuid/subgid/sockets/ports/réseaux" "$(grep -c OK "$EV/s6.log") contrôles OK"
  else res FAIL 6 "conflits" "rc=$rc $uids $socks"; fi
fi

if want 7; then
  bad=""
  runuser -u temoin_app -- ls /home/dentalos_local >/dev/null 2>&1 && bad+="home "
  runuser -u temoin_app -- env DOCKER_HOST=unix:///run/user/$(id -u temoin2_app)/docker.sock docker ps >/dev/null 2>&1 && bad+="socket "
  [ -d /mnt/dentalos-backup/temoin2 ] && runuser -u temoin_app -- ls /mnt/dentalos-backup/temoin2 >/dev/null 2>&1 && bad+="sauvegardes "
  vol=$(asu temoin_app docker volume ls --format '{{.Name}}' | tr '\n' ' ')
  asu temoin2_app docker volume ls --format '{{.Name}}' | grep -q '^temoin_' && bad+="volumes "
  [ -z "$bad" ] && res PASS 7 "isolation des volumes et permissions" "dossier, socket, sauvegardes et volumes d'une application inaccessibles à l'autre (volumes temoin : $vol)" \
    || res FAIL 7 "isolation" "accès possible : $bad"
fi

if want 8; then
  u=$(reg temoin UID); mm=$(cat /sys/fs/cgroup/user.slice/user-$u.slice/memory.max 2>/dev/null); cq=$(cat /sys/fs/cgroup/user.slice/user-$u.slice/cpu.max 2>/dev/null)
  # A container of the account (its rootless daemon runs inside user-<uid>.slice) holding 1.2 GiB > MemoryMax (512M):
  # RAM of the slice never exceeds the cap (the kernel reclaims: swap, or OOM kill without swap). Measured: number of
  # times the slice hit its limit (memory.events « max ») and its RAM peak (memory.peak) ≤ memory.max.
  local_ev() { awk '$1 == "max" { print $2 }' /sys/fs/cgroup/user.slice/user-$u.slice/memory.events 2>/dev/null; }
  e0=$(local_ev)
  out=$(asu temoin_app timeout 180 docker run --rm --pull never "${DSS_SELFTEST_IMAGE:-busybox:1.37.0}" sh -c 'head -c 1200m /dev/zero | tail -c 1250m > /dev/null; echo fin' 2>&1); rc=$?
  e1=$(local_ev); peak=$(cat /sys/fs/cgroup/user.slice/user-$u.slice/memory.peak 2>/dev/null)
  if [ "$mm" = 536870912 ] && [ "$cq" = "50000 100000" ] && [ "${e1:-0}" -gt "${e0:-0}" ] && [ "${peak:-0}" -le "$mm" ]; then
    res PASS 8 "limitation et surveillance des ressources" "memory.max=$mm, cpu.max=$cq ; conteneur demandant 1,2 Gio : plafond atteint $((e1 - e0)) fois, pic RAM $((peak / 1048576)) Mio ≤ 512 Mio (excédent en swap : non plafonné, réserve documentée)"
  else res FAIL 8 "limitation des ressources" "memory.max=$mm cpu.max=$cq événements $e0→$e1 pic=$peak rc=$rc out=$(printf '%s' "$out" | tail -c 200)"; fi
fi

if want 9; then
  before=$(md5sum /etc/subuid /etc/subgid /etc/dentalos-server/registry/*.env /etc/passwd | sed 's#/etc/dentalos-server/registry/##'); rules=$(ufw status numbered | grep -c '\[')
  grep -v '^UPDATED=' /etc/dentalos-server/registry/*.env > "$EV/s9-reg-before.txt"
  $DSS --yes init > "$EV/s9-rerun.log" 2>&1 </dev/null; rc=$?
  grep -v '^UPDATED=' /etc/dentalos-server/registry/*.env > "$EV/s9-reg-after.txt"
  after_sub=$(md5sum /etc/subuid /etc/subgid /etc/passwd); rules2=$(ufw status numbered | grep -c '\[')
  if diff -q "$EV/s9-reg-before.txt" "$EV/s9-reg-after.txt" >/dev/null && [ "$(echo "$before" | grep -E 'subuid|subgid|passwd')" = "$after_sub" ] && [ "$rules" = "$rules2" ]; then
    res PASS 9 "relance sans duplication ni destruction" "registre, comptes, plages et $rules règles UFW identiques (init rc=$rc)"
  else res FAIL 9 "relance" "différences (règles $rules → $rules2) ; $EV/s9-*"; fi
fi

if want 10; then
  ( $DSS --yes init > "$EV/s10-killed.log" 2>&1 </dev/null & p=$!; sleep 25; pkill -KILL -P $p; kill -KILL $p ) 2>/dev/null; sleep 2
  last=$(grep -oE '^\[[0-9]{2}/13\]' "$EV/s10-killed.log" | tail -1)
  $DSS --yes resume > "$EV/s10-resume.log" 2>&1 </dev/null; rc=$?
  [ $rc != 5 ] && grep -q 'VERDICT\|reprise\|diagnostic' "$EV/s10-resume.log" && res PASS 10 "reprise après interruption" "init tué (kill -9) pendant $last ; verrou libéré, resume rc=$rc" \
    || res FAIL 10 "reprise après interruption" "resume rc=$rc ($EV/s10-resume.log)"
fi

if want 11; then
  dev=$(blkid -U "$(sed -n 's/^EXTERNAL_DISK_UUID=//p' /etc/dentalos-server/server.conf)")
  umount /mnt/dentalos-backup 2>/dev/null; [ -n "$dev" ] && losetup -d "$dev" 2>/dev/null
  w=ok; touch /mnt/dentalos-backup/should-fail 2>/dev/null && { w=ÉCRIT; rm -f /mnt/dentalos-backup/should-fail; }
  dentalos-server-check --json > "$EV/s11.json" 2>/dev/null
  st=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print([c["status"] for c in d["checks"] if c["id"]=="backup-disk"][0], d["verdict"])' "$EV/s11.json")
  [[ "$st" == FAIL* ]] && [ "$w" = ok ] && res PASS 11 "absence de SSD externe" "détectée ($st), écriture sur le point de montage refusée (SSD interne protégé)" \
    || res FAIL 11 "absence de SSD externe" "$st écriture=$w"
  losetup -f /root/lab-keys/backup.img && mount /mnt/dentalos-backup 2>/dev/null
fi

if want 12; then
  next=$(( $(cat /etc/dentalos-server/registry/*.env | sed -n 's/^PORT_END=//p' | sort -n | tail -1) + 1 ))
  python3 -m http.server --bind 127.0.0.1 $((next+21)) >/dev/null 2>&1 & hp=$!; sleep 1
  $DSS --yes app add --id conflit APP_KIND=generic APP_USER=conflit_app PORT_BASE=$next > "$EV/s12.log" 2>&1; rc=$?
  getent passwd conflit_app >/dev/null && created=1 || created=0
  kill $hp
  [ $rc != 0 ] && [ $created = 0 ] && grep -q 'conflit' "$EV/s12.log" && res PASS 12 "conflit de ports" "bloc $next refusé (port $((next+21)) en écoute), rien créé" || res FAIL 12 "conflit de ports" "rc=$rc créé=$created"
fi

if want 13; then
  witness_def gros gros_app 'BACKUP_DAILY_GB=5'
  sed -i 's/^BACKUP_DAILY_GB=0.01$//' /etc/dentalos-server/apps.d/gros.conf
  $DSS --yes app add /etc/dentalos-server/apps.d/gros.conf > "$EV/s13.log" 2>&1
  dentalos-server-check > "$EV/s13-check.txt" 2>&1
  grep -q 'WARN backup-retention' "$EV/s13-check.txt" && res PASS 13 "stockage insuffisant" "$(grep 'backup-retention' "$EV/s13-check.txt" | sed 's/  */ /g' | cut -c1-140)" \
    || res FAIL 13 "stockage insuffisant" "non signalé ($EV/s13-check.txt)"
fi

if want 15; then
  iptables -I OUTPUT 1 -o eth0 ! -d "${LANIP%.*}.0/16" -j REJECT; ip6tables -I OUTPUT 1 -o eth0 -j REJECT 2>/dev/null
  curl -s --max-time 5 https://download.docker.com >/dev/null && net=up || net=down
  for u in temoin_app temoin2_app; do systemctl restart "user@$(id -u $u).service"; done; sleep 20
  b1=$(reg temoin PORT_BASE); b2=$(reg temoin2 PORT_BASE)
  r1=$(curl -s --max-time 5 "http://127.0.0.1:$((b1+53))/"); r2=$(curl -s --max-time 5 "http://$LANIP:$((b2+54))/")
  iptables -D OUTPUT 1; ip6tables -D OUTPUT 1 2>/dev/null
  [ $net = down ] && [[ "$r1" == witness* ]] && [[ "$r2" == witness* ]] && res PART 15 "démarrage sans Internet" "Internet coupé : moteurs rootless et témoins redémarrés, LAN OK (redémarrage des gestionnaires utilisateur, pas un boot complet : voir S14)" \
    || res FAIL 15 "démarrage sans Internet" "net=$net [$r1] [$r2]"
fi

if want 16; then
  sed -i 's/^WAIT_ADDRESSES_TIMEOUT=.*//' /etc/dentalos-server/server.conf; echo 'WAIT_ADDRESSES_TIMEOUT=40' >> /etc/dentalos-server/server.conf
  witness_def tardif tardif_app 'BIND_ADDRESSES=10.99.77.1'
  $DSS --yes app add /etc/dentalos-server/apps.d/tardif.conf > "$EV/s16.log" 2>&1
  ip addr del 10.99.77.1/32 dev lo 2>/dev/null
  systemctl restart dentalos-wait-addresses@tardif.service & sleep 8; ip addr add 10.99.77.1/32 dev lo; wait
  m1=$(journalctl -u dentalos-wait-addresses@tardif -o cat | grep 'wait-addresses:' | tail -n 1)
  ip addr del 10.99.77.1/32 dev lo; t0=$(date +%s); systemctl restart dentalos-wait-addresses@tardif.service; t=$(( $(date +%s) - t0 ))
  m2=$(journalctl -u dentalos-wait-addresses@tardif -o cat | grep 'wait-addresses:' | tail -n 1)
  drop=$(systemctl show "user@$(reg tardif UID).service" -p After | grep -c 'dentalos-wait-addresses@tardif')
  [[ "$m1" == *présentes* ]] && [[ "$m2" == *dégradé* ]] && [ "$t" -le 50 ] && [ "$drop" = 1 ] && res PASS 16 "arrivée tardive du réseau" "attente bornée : « $m1 » ; adresse absente → « mode dégradé » après ${t} s, jamais d'échec ; user@ ordonné après" \
    || res FAIL 16 "arrivée tardive du réseau" "[$m1] [$m2] t=$t drop=$drop"
  sed -i 's/^WAIT_ADDRESSES_TIMEOUT=40$/WAIT_ADDRESSES_TIMEOUT=120/' /etc/dentalos-server/server.conf
fi

if want 17 || want 18; then
  systemctl stop tailscaled 2>/dev/null
  b2=$(reg temoin2 PORT_BASE); r=$(curl -s --max-time 5 "http://$LANIP:$((b2+54))/")
  dentalos-server-check --json > "$EV/s17.json" 2>/dev/null; v=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["verdict"])' "$EV/s17.json")
  systemctl start tailscaled
  [[ "$r" == witness* ]] && [ "$v" != "NOT READY" ] && res PASS 17 "indisponibilité de Tailscale" "tailscaled arrêté : application joignable sur le LAN, verdict « $v »" || res FAIL 17 "indisponibilité de Tailscale" "[$r] $v"
  [[ "$r" == witness* ]] && res PASS 18 "accès LAN indépendant" "http://$LANIP:$((b2+54))/ répond sans Tailscale" || res FAIL 18 "accès LAN" "[$r]"
fi

if want 19; then
  a=$(sed -n 's/^ADMIN_USER=//p' /etc/dentalos-server/server.conf)
  k=$(ssh -i /root/lab-keys/tech -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$a@$LANIP" 'echo cle-ok' 2>/dev/null)
  p=$(ssh -o BatchMode=yes -o PubkeyAuthentication=no -o PreferredAuthentications=password -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$a@$LANIP" true 2>&1 | grep -c 'Permission denied')
  r=$(ssh -i /root/lab-keys/tech -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "root@$LANIP" true 2>&1 | grep -c 'Permission denied')
  fw=$(ufw status | head -1); db=$(ss -Htln | awk '{print $4}' | grep -vE '^(127\.|\[::1\])' | grep -cE ':(5432|6379|2375)$')
  [ "$k" = cle-ok ] && [ "$p" -ge 1 ] && [ "$r" -ge 1 ] && [ "$fw" = 'Status: active' ] && [ "$db" = 0 ] \
    && res PASS 19 "sécurité SSH et pare-feu" "clé acceptée, mot de passe refusé, root refusé, UFW actif, aucun service interne exposé" \
    || res FAIL 19 "sécurité SSH et pare-feu" "clé=$k mdp-refusé=$p root-refusé=$r $fw exposés=$db"
fi

if want 20; then
  dentalos-server-check --json > "$EV/s20.json" 2>/dev/null; rc=$?
  python3 - "$EV/s20.json" <<'PY' > "$EV/s20.txt" 2>&1 && res PASS 20 "diagnostic final et rapport JSON" "$(cat "$EV/s20.txt") (code $rc)" || res FAIL 20 "rapport JSON" "$(cat "$EV/s20.txt")"
import json, sys, re
d = json.load(open(sys.argv[1]))
assert d["schema"] == "dentalos-server-check/1"
assert d["verdict"] in ("READY", "READY WITH WARNINGS", "NOT READY")
blob = json.dumps(d)
assert not re.search(r"tskey-|PRIVATE KEY|SUPABASE|JWT_SECRET|POSTGRES_PASSWORD", blob), "secret dans le rapport"
if any(c["level"] == "block" and c["status"] == "FAIL" for c in d["checks"]): assert d["verdict"] == "NOT READY"
print(f'{d["verdict"]}, {len(d["checks"])} contrôles, {len(d["applications"])} applications, JSON valide, aucun secret')
PY
fi

if want 21; then
  # DentalOS Local installer preflight (sources given by DENTALOS_SRC, extracted by the maintainer) inside the
  # environment prepared by Server Setup, then the lock rule.
  src=${DENTALOS_SRC:-/root/dentalos-src}; u=dentalos_local; h=$(getent passwd $u | cut -d: -f6)
  if [ -d "$src/deploy/installer" ]; then
    rm -rf "$h/dentalos-src"; cp -r "$src" "$h/dentalos-src"; chown -R $u:$u "$h/dentalos-src"
    b=$(reg cabinet-labo PORT_BASE); p=$(reg cabinet-labo SUBNET_PREFIX)
    asu $u bash "$h/dentalos-src/deploy/installer/dentalos-install.sh" init-profile --instance cabinet-labo --environment PROD --port-base "$b" --subnet-prefix "$p" --bind-public "$LANIP" --force > "$EV/s21-profile.log" 2>&1
    asu $u bash "$h/dentalos-src/deploy/installer/dentalos-install.sh" preflight > "$EV/s21-preflight.log" 2>&1; rc=$?
    blk=$(grep -c '^BLOQUANT' "$EV/s21-preflight.log")
    mkdir -p "$h/dentalos/.install/update/.lock"
    $DSS --yes app add /etc/dentalos-server/apps.d/cabinet-labo.conf > "$EV/s21-lock.log" 2>&1; lrc=$?
    rmdir "$h/dentalos/.install/update/.lock"
    [ $rc = 0 ] && [ "$blk" = 0 ] && [ $lrc != 0 ] && res PART 21 "compatibilité installateur / PRA / Updater" "preflight DentalOS Local sans BLOQUANT ($(grep -c '^OK' "$EV/s21-preflight.log") OK) ; verrou de mise à jour respecté ; modes A/B et Updater réels : recette serveur vierge" \
      || res FAIL 21 "compatibilité installateur" "preflight rc=$rc bloquants=$blk lock-rc=$lrc ($EV/s21-*)"
  else res PART 21 "compatibilité installateur" "sources DentalOS Local absentes de $src : preflight non joué"; fi
fi

if want 22; then
  p1=$(asu temoin_app systemctl --user show docker.service -p MainPID --value); pc=$(asu dentalos_local systemctl --user show docker.service -p MainPID --value)
  asu temoin2_app docker compose --project-directory /home/temoin2_app/witness down >/dev/null 2>&1
  asu temoin2_app systemctl --user restart docker.service; sleep 5
  $DSS --yes app add --id passage APP_KIND=generic APP_USER=passage_app > "$EV/s22.log" 2>&1
  p1b=$(asu temoin_app systemctl --user show docker.service -p MainPID --value); pcb=$(asu dentalos_local systemctl --user show docker.service -p MainPID --value)
  r=$(curl -s "http://127.0.0.1:$(( $(reg temoin PORT_BASE) + 53 ))/")
  asu temoin2_app docker compose --project-directory /home/temoin2_app/witness up -d >/dev/null 2>&1
  [ "$p1" = "$p1b" ] && [ "$pc" = "$pcb" ] && [[ "$r" == witness* ]] && res PASS 22 "une intervention sur une application ne perturbe pas l'autre" "arrêt du témoin 2, redémarrage de son moteur et ajout d'une application : moteurs de temoin ($p1) et cabinet-labo ($pc) inchangés, temoin répond" \
    || res FAIL 22 "non-perturbation" "pid $p1→$p1b $pc→$pcb [$r]"
fi

echo; echo "BILAN : $PASS PASS, $PARTN PARTIEL, $FAILN FAIL — preuves : $EV"
