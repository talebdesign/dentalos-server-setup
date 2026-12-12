#!/bin/bash
# DentalOS Server Setup — acceptance of the technician's path on a BLANK, DISPOSABLE Ubuntu Server 24.04 (lab only).
# Run as root in the lab:  bash recette-rc.sh <release folder> <lab allowed_signers> <lab admin public key> <lab admin private key>
# The release folder is served by a local HTTP server reproducing GitHub's URL layout (the real repository is not
# published yet); everything else is real: verification, installation, menu, preparation, SSH rollback, apps.
# Output: « PASS|FAIL|PART R<n> title — detail » lines in /root/recette-rc/results.txt, evidence next to it.
set -u
REL=$1 SIGNERS=$2 PUB=$3 PRIV=$4
EV=/root/recette-rc; rm -rf "$EV"; mkdir -p "$EV"
V=$(sed -n 's/.*"version": "\(.*\)",/\1/p' "$REL/manifest.json" | head -n 1)
ADM=technicien
P=0 F=0 PA=0
res() { printf '%s R%s %s — %s\n' "$1" "$2" "$3" "$4" | tee -a "$EV/results.txt"; case $1 in PASS) P=$((P+1));; FAIL) F=$((F+1));; PART) PA=$((PA+1));; esac; }
as_adm() { runuser -u "$ADM" -- bash -c "cd ~ && $1"; }
LANIP=$(ip -4 -o addr show dev "$(ip -4 route show default | awk '{print $5; exit}')" | awk '{sub(/\/.*/,"",$4); print $4; exit}')
LANNET=$(ip -4 -o route show dev "$(ip -4 route show default | awk '{print $5; exit}')" scope link | awk '$1 ~ /\// {print $1; exit}')

# ---- R1 prerequisites of the ISO contract (what any Ubuntu Server 24.04 install provides) ------------------------
export DEBIAN_FRONTEND=noninteractive
dpkg -s openssh-server >/dev/null 2>&1 || { apt-get update -q >/dev/null; apt-get install -y -q openssh-server >/dev/null; }
systemctl enable --now ssh.socket >/dev/null 2>&1; systemctl stop ssh.service >/dev/null 2>&1; rm -rf /run/sshd   # fresh: socket-activated
id "$ADM" >/dev/null 2>&1 || { useradd -m -s /bin/bash -G sudo "$ADM"; echo "$ADM:LabOnly-$(date +%s)" | chpasswd; }
echo "$ADM ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/90-lab-$ADM; chmod 440 /etc/sudoers.d/90-lab-$ADM   # lab automation only
install -d -m 700 -o "$ADM" -g "$ADM" "/home/$ADM/.ssh"; install -m 600 -o "$ADM" -g "$ADM" "$PUB" "/home/$ADM/.ssh/authorized_keys"
install -m 600 "$PRIV" /root/lab-key; install -m 644 "$PUB" /root/lab-key.pub
for t in curl tar gzip sha256sum ssh-keygen sudo python3; do command -v $t >/dev/null || miss="${miss:-} $t"; done
[ -z "${miss:-}" ] && res PASS 1 "prérequis Ubuntu (contrat ISO)" "outils présents, sshd par socket, $ADM sudo, clé" || res FAIL 1 "prérequis" "absents :$miss"

# ---- local « GitHub » ---------------------------------------------------------------------------------------------
GH=/srv/gh; rm -rf "$GH"; mkdir -p "$GH/talebdesign/dentalos-server-setup/releases/download/v$V" "$GH/raw/talebdesign/dentalos-server-setup/v$V/keys"
cp "$REL"/* "$GH/talebdesign/dentalos-server-setup/releases/download/v$V/"
cp "$SIGNERS" "$GH/raw/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers"
# A small HTTP server WITH byte ranges (like GitHub), so that « curl -C - » resume is really exercised.
cat > /root/range-server.py <<'PY'
import http.server, os, re, sys
class H(http.server.SimpleHTTPRequestHandler):
    def send_head(self):
        path = self.translate_path(self.path); rng = self.headers.get("Range")
        if not rng or not os.path.isfile(path): return super().send_head()
        size = os.path.getsize(path); m = re.match(r"bytes=(\d+)-", rng); start = int(m.group(1)) if m else 0
        if start >= size: self.send_error(416); return None
        f = open(path, "rb"); f.seek(start)
        self.send_response(206); self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Range", f"bytes {start}-{size - 1}/{size}"); self.send_header("Content-Length", str(size - start))
        self.end_headers(); return f
    def log_message(self, *a): pass
os.chdir(sys.argv[1]); http.server.ThreadingHTTPServer(("127.0.0.1", 8088), H).serve_forever()
PY
python3 /root/range-server.py "$GH" & HTTP=$!; sleep 1
B="http://127.0.0.1:8088/talebdesign/dentalos-server-setup/releases/download/v$V"; RAW="http://127.0.0.1:8088/raw/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers"
FPR=$(grep -v '^#' "$SIGNERS" | awk '{ print $(NF-1), $NF }' | ssh-keygen -lf - | awk '{ print $2 }')

# ---- R2 download as documented (docs/installation.md § 1), failure and resume ------------------------------------
as_adm "rm -rf dentalos-server-setup && mkdir -p dentalos-server-setup && cd dentalos-server-setup && curl -fsSL --remote-name-all $B/dentalos-server-setup-9.9.9.tar.gz" > "$EV/r2-404.log" 2>&1; r404=$?
as_adm "cd dentalos-server-setup && curl -fsS --limit-rate 20k -o dentalos-server-setup-$V.tar.gz $B/dentalos-server-setup-$V.tar.gz & p=\$!; sleep 2; kill \$p; wait \$p; ls -l dentalos-server-setup-$V.tar.gz | awk '{print \$5}'" > "$EV/r2-partial.txt" 2>&1
as_adm "cd dentalos-server-setup && curl -fsS -C - -o dentalos-server-setup-$V.tar.gz $B/dentalos-server-setup-$V.tar.gz && curl -fsSL --remote-name-all $B/verify-release.sh $B/manifest.json $B/manifest.json.sig $B/CHANGELOG.md $B/SHA256SUMS $B/SHA256SUMS.sig && curl -fsSL -o allowed_signers $RAW" > "$EV/r2-dl.log" 2>&1; rdl=$?
[ $r404 != 0 ] && [ $rdl = 0 ] && res PASS 2 "téléchargement (échec 404, reprise -C -)" "404 → code $r404 ; partiel $(cat "$EV/r2-partial.txt" | tail -1) octets, reprise complète" || res FAIL 2 "téléchargement" "404=$r404 dl=$rdl"

# ---- R3 verification as an ordinary user, then installation --------------------------------------------------------
as_adm "cd dentalos-server-setup && bash verify-release.sh --fingerprint $FPR --expect-version $V" > "$EV/r3-verify.log" 2>&1; rv=$?
as_adm "cd dentalos-server-setup/dentalos-server-setup-$V && sudo bin/dentalos-server-setup verify && sudo bin/dentalos-server-setup self-install" > "$EV/r3-install.log" 2>&1; ri=$?
if [ $rv = 0 ] && [ $ri = 0 ] && command -v dentalos-server-setup >/dev/null; then res PASS 3 "vérification + verify + self-install" "$(grep -c '\[OK\]' "$EV/r3-verify.log") contrôles OK, $(dentalos-server-setup version)"
else res FAIL 3 "vérification/installation" "verify-release=$rv install=$ri — ARRÊT de la recette (suite sans objet)"; kill $HTTP 2>/dev/null; echo "BILAN RC : $P PASS, $PA PARTIEL, $F FAIL (interrompu)"; exit 1; fi

# ---- R4 menu: diagnostic, then the configuration wizard (keyboard simulated), invalid input, cancel ----------------
printf '1\n\n0\n' | dentalos-server-setup --no-color menu > "$EV/r4-menu-diag.log" 2>&1; rm1=$?
printf 'x\n99\nq\n' | dentalos-server-setup --no-color menu > "$EV/r4-menu-invalid.log" 2>&1; rm2=$?
printf 'c\n%s\n%s\nAfrica/Casablanca\n%s\n%s\no\no\nlabo-fictif.ts.net\n\n90\nn\n\n0\n' "$ADM" "" "$LANNET" "$LANIP" | SUDO_USER=$ADM dentalos-server-setup --no-color menu > "$EV/r4-cancel.log" 2>&1
cancelled=$([ ! -f /etc/dentalos-server/server.conf ] && echo yes || echo no)
printf 'c\n%s\n%s\nAfrica/Casablanca\n%s\n%s\no\no\nlabo-fictif.ts.net\n\n90\no\n\n0\n' "$ADM" "" "$LANNET" "$LANIP" | SUDO_USER=$ADM dentalos-server-setup --no-color menu > "$EV/r4-configure.log" 2>&1
grep -q 'VERDICT' "$EV/r4-menu-diag.log" && [ $rm1 = 0 ] && [ $rm2 = 0 ] && [ "$cancelled" = yes ] && [ -f /etc/dentalos-server/server.conf ] \
  && res PASS 4 "menu : diagnostic, entrée invalide, annulation, assistant de configuration" "administrateur $ADM détecté, LAN $LANNET, annulation sans écriture, configuration validée" \
  || res FAIL 4 "menu" "diag=$rm1 invalide=$rm2 annulé=$cancelled conf=$([ -f /etc/dentalos-server/server.conf ] && echo oui)"
cp /etc/dentalos-server/server.conf "$EV/server.conf" 2>/dev/null

# ---- R5 preparation; SSH and firewall NOT confirmed → real automatic rollback after 10 minutes ---------------------
t0=$(date +%s); dentalos-server-setup --no-color --yes init > "$EV/r5-init.log" 2>&1 </dev/null; rinit=$?; t1=$(( $(date +%s) - t0 ))
[ $rinit = 4 ] && res PASS 5 "préparation (13 étapes), confirmations en attente" "code 4 (action humaine) en ${t1} s ; $(grep -E '^VERDICT' "$EV/r5-init.log")" || res FAIL 5 "préparation" "code $rinit ($EV/r5-init.log)"
O="-o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"
pw_during=$(sshd -T 2>/dev/null | awk '$1=="passwordauthentication"{print $2}'); ufw_during=$(ufw status | head -1)
echo "attente de l'expiration des retours arrière (10 min)…"; sleep 630
pw_after=$(sshd -T 2>/dev/null | awk '$1=="passwordauthentication"{print $2}'); ufw_after=$(ufw status | head -1)
k=$(ssh -i /root/lab-key $O "$ADM@$LANIP" 'echo cle-ok' 2>&1 | tail -1)
[ "$pw_during" = no ] && [ "$pw_after" = yes ] && [ "$ufw_after" = "Status: inactive" ] && [ "$k" = cle-ok ] \
  && res PASS 6 "perte de session simulée : retour arrière automatique SSH et pare-feu" "pendant : mots de passe $pw_during, $ufw_during ; 10 min sans confirmation : mots de passe $pw_after, $ufw_after ; accès par clé conservé" \
  || res FAIL 6 "retour arrière automatique" "pendant=$pw_during/$ufw_during après=$pw_after/$ufw_after clé=$k"
dentalos-server-setup --no-color ssh confirm > "$EV/r6-late-confirm.log" 2>&1; lc=$?
[ $lc = 1 ] && grep -q 'durcissement SSH absent' "$EV/r6-late-confirm.log" && res PASS 7 "confirmation tardive refusée" "« $(grep -o 'durcissement SSH absent[^:]*' "$EV/r6-late-confirm.log" | head -1) »" || res FAIL 7 "confirmation tardive" "code $lc"

# ---- R8 re-apply, test a NEW connection, confirm ------------------------------------------------------------------
dentalos-server-setup --no-color --yes step 08 > "$EV/r8-ssh.log" 2>&1; dentalos-server-setup --no-color --yes step 09 > "$EV/r8-fw.log" 2>&1
k=$(ssh -i /root/lab-key $O "$ADM@$LANIP" 'echo cle-ok' 2>&1 | tail -1)
p=$(ssh $O -o PubkeyAuthentication=no -o PreferredAuthentications=password "$ADM@$LANIP" true 2>&1 | grep -c 'Permission denied')
r=$(ssh -i /root/lab-key $O "root@$LANIP" true 2>&1 | grep -c 'Permission denied')
if [ "$k" = cle-ok ] && [ "$p" -ge 1 ] && [ "$r" -ge 1 ] && [ "$(sshd -T | awk '$1=="passwordauthentication"{print $2}')" = no ] && ufw status | grep -q '^Status: active'    && dentalos-server-setup ssh confirm >/dev/null && dentalos-server-setup firewall confirm >/dev/null; then
  res PASS 8 "nouvelle connexion testée puis confirmations" "clé OK, mot de passe et root refusés, UFW $(ufw status | head -1 | cut -d' ' -f2), minuteurs annulés"
else res FAIL 8 "confirmations" "clé=$k mdp=$p root=$r"; fi

# ---- R9 environments: DentalOS Local through the wizard, Sanad and a custom witness from the CLI ------------------
printf '3\n1\ncabinet-labo\ndentalos_local\nDentalOS Local (labo)\n6G\n250%%\n54/tcp:lan,64/tcp:lan\n53\nsvc:dentalos-labo\n%s\no\n\n0\n' /root/lab-key.pub \
  | dentalos-server-setup --no-color menu > "$EV/r9-wizard.log" 2>&1
dentalos-server-setup --no-color --yes app add --id sanad-labo APP_KIND=sanad APP_USER=sanad_labo > "$EV/r9-sanad.log" 2>&1; rs=$?
printf 'APP_ID=temoin\nAPP_KIND=witness\nAPP_USER=temoin_app\nMEMORY_MAX=512M\nCPU_QUOTA=50%%\nEXPOSE=54/tcp:lan\nBACKEND_PORT=53\n' > /etc/dentalos-server/apps.d/temoin.conf; chmod 644 /etc/dentalos-server/apps.d/temoin.conf
dentalos-server-setup --no-color --yes app add /etc/dentalos-server/apps.d/temoin.conf > "$EV/r9-temoin.log" 2>&1 && dentalos-server-setup --no-color app witness-deploy temoin >> "$EV/r9-temoin.log" 2>&1; rt=$?
dentalos-server-setup --no-color app conflicts > "$EV/r9-conflicts.log" 2>&1; rc=$?
[ -f /etc/dentalos-server/registry/cabinet-labo.env ] && [ $rs = 0 ] && [ $rt = 0 ] && [ $rc = 0 ] \
  && res PASS 9 "environnements DentalOS Local (assistant), Sanad, personnalisé" "$(dentalos-server-setup app list 2>/dev/null | awk 'NR>2 && NF>5 {printf "%s:%s ", $1, $5}')" \
  || res FAIL 9 "environnements" "assistant=$([ -f /etc/dentalos-server/registry/cabinet-labo.env ] && echo ok) sanad=$rs témoin=$rt conflits=$rc"

# ---- R10 limits: changed by the technician, applied by systemd, effective in the cgroup ----------------------------
sed -i 's/^MEMORY_MAX=512M/MEMORY_MAX=768M/' /etc/dentalos-server/apps.d/temoin.conf
dentalos-server-setup --no-color --yes app add /etc/dentalos-server/apps.d/temoin.conf > "$EV/r10.log" 2>&1
u=$(id -u temoin_app); mm=$(cat /sys/fs/cgroup/user.slice/user-$u.slice/memory.max 2>/dev/null)
mmd=$(cat /sys/fs/cgroup/user.slice/user-$(id -u dentalos_local).slice/memory.max 2>/dev/null)
[ "$mm" = 805306368 ] && [ "$mmd" = 6442450944 ] && res PASS 10 "plafonds modifiables et effectifs" "témoin 512M → 768M effectif ($mm) ; DentalOS Local 6G effectif ($mmd)" || res FAIL 10 "plafonds" "témoin=$mm dentalos=$mmd"

# ---- R11 access sheet ---------------------------------------------------------------------------------------------
dentalos-server-setup --no-color access-sheet cabinet-labo > "$EV/r11.log" 2>&1
f=$(ls -t /var/log/dentalos-server/reports/acces-cabinet-labo-*.md 2>/dev/null | head -1)
[ -n "$f" ] && [ -s "${f%.md}.html" ] && ! grep -Eqi 'tskey|PRIVATE KEY|LabOnly' "$f" "${f%.md}.html" \
  && res PASS 11 "fiche d'accès client (Markdown + HTML, sans secret)" "$(basename "$f")" || res FAIL 11 "fiche d'accès" "$f"
cp "$f" "${f%.md}.html" "$EV/" 2>/dev/null

# ---- R12 update of Server Setup: another version side by side, environments untouched, back to the previous -----
before=$(md5sum /etc/dentalos-server/registry/*.env /etc/subuid /etc/passwd | md5sum); pid=$(runuser -u temoin_app -- env XDG_RUNTIME_DIR=/run/user/$u systemctl --user show docker -p MainPID --value)
mkdir -p /opt/dentalos-server-setup/0.0.0-lab && cp -a /opt/dentalos-server-setup/current/. /opt/dentalos-server-setup/0.0.0-lab/ && echo 0.0.0-lab > /opt/dentalos-server-setup/0.0.0-lab/VERSION
ln -sfn /opt/dentalos-server-setup/0.0.0-lab /opt/dentalos-server-setup/current; v1=$(dentalos-server-setup version)
ln -sfn "/opt/dentalos-server-setup/$V" /opt/dentalos-server-setup/current; v2=$(dentalos-server-setup version)
after=$(md5sum /etc/dentalos-server/registry/*.env /etc/subuid /etc/passwd | md5sum); pid2=$(runuser -u temoin_app -- env XDG_RUNTIME_DIR=/run/user/$u systemctl --user show docker -p MainPID --value)
[ "$before" = "$after" ] && [ "$pid" = "$pid2" ] && [[ "$v1" == *0.0.0-lab* ]] && [[ "$v2" == *"$V"* ]] \
  && res PASS 12 "mise à jour et retour arrière de Server Setup" "bascule $v1 → $v2 ; registre, comptes et moteurs (PID $pid) inchangés" || res FAIL 12 "mise à jour" "$v1 / $v2 pid $pid→$pid2"
rm -rf /opt/dentalos-server-setup/0.0.0-lab

# ---- R13 idempotent re-run and final report ----------------------------------------------------------------------
m0=$(md5sum /etc/subuid /etc/subgid /etc/passwd /etc/dentalos-server/registry/*.env | grep -v registry); n0=$(ufw status numbered | grep -c '\[')
dentalos-server-setup --no-color --yes init > "$EV/r13-rerun.log" 2>&1 </dev/null; rr=$?
m1=$(md5sum /etc/subuid /etc/subgid /etc/passwd); n1=$(ufw status numbered | grep -c '\[')
dentalos-server-check --json > "$EV/final.json" 2>/dev/null; rf=$?
verdict=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["verdict"], d["counts"])' "$EV/final.json")
[ "$m0" = "$(echo "$m1")" ] && [ "$n0" = "$n1" ] && [ "$n1" -gt 0 ] && [ $rr = 0 -o $rr = 10 ] && { [ $rf = 0 ] || [ $rf = 10 ]; } && res PASS 13 "relance idempotente et diagnostic final" "init code $rr, $n1 règles UFW identiques ; $verdict" || res FAIL 13 "relance / diagnostic" "règles $n0→$n1 check=$rf $verdict"

kill $HTTP 2>/dev/null
echo; echo "BILAN RC : $P PASS, $PA PARTIEL, $F FAIL — preuves : $EV"
