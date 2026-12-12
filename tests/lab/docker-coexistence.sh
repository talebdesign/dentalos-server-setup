#!/bin/bash
# DentalOS Server Setup — coexistence with an EXISTING system Docker (disposable lab only, run as root):
#   bash docker-coexistence.sh <extracted, verified dentalos-server-setup folder>
# D1 Ubuntu's docker.io running a container  → Server Setup REFUSES before changing Docker; container intact.
# D2 Docker's official docker-ce (system daemon) running a container → preserved, never stopped/disabled/upgraded;
#    applications still get their own rootless daemons.
# D3 the same system daemon stopped (installed but inactive) → still recognised as pre-existing, never disabled.
set -u
SRC=$1; EV=/root/docker-coexistence; rm -rf "$EV"; mkdir -p "$EV"
P=0 F=0; res() { printf '%s D%s %s — %s\n' "$1" "$2" "$3" "$4" | tee -a "$EV/results.txt"; [ "$1" = PASS ] && P=$((P+1)) || F=$((F+1)); }
export DEBIAN_FRONTEND=noninteractive
(cd "$SRC" && bash bin/dentalos-server-setup verify >/dev/null && bash bin/dentalos-server-setup self-install >/dev/null) || { echo "installation de l'outil impossible"; exit 1; }
mkdir -p /etc/dentalos-server/apps.d
cat > /etc/dentalos-server/server.conf <<'EOC'
# lab: system Docker coexistence
DSS_CONFIG_VERSION=1
ADMIN_USER=labadmin
ADMIN_SET_PASSWORD=0
UPDATE_POLICY=none
FIREWALL=skip
TAILSCALE=skip
EOC
chmod 644 /etc/dentalos-server/server.conf
id labadmin >/dev/null 2>&1 || useradd -m -s /bin/bash -G sudo labadmin
dentalos-server-setup --no-color --yes step 03 > "$EV/step03.log" 2>&1 || { echo "étape 03 en échec"; exit 1; }   # normal order: dependencies first

# ---- D1: docker.io ------------------------------------------------------------------------------------------------
apt-get update -q >/dev/null; apt-get install -y -q docker.io >/dev/null 2>&1
systemctl enable --now docker >/dev/null 2>&1
docker run -d --name existing-app --restart unless-stopped busybox:1.37.0 sleep 100000 >/dev/null 2>&1
c0=$(docker inspect -f '{{.State.Running}} {{.Id}}' existing-app 2>/dev/null)
dentalos-server-setup --no-color --yes step 04 > "$EV/d1.log" 2>&1; r=$?
c1=$(docker inspect -f '{{.State.Running}} {{.Id}}' existing-app 2>/dev/null)
dpkg -s docker.io >/dev/null 2>&1 && ok=installed || ok=REMOVED
[ $r != 0 ] && [ "$c0" = "$c1" ] && [[ "$c1" == true* ]] && [ $ok = installed ] && grep -q "docker.io" "$EV/d1.log" \
  && res PASS 1 "docker.io d'Ubuntu en service" "étape 04 refusée (code $r) : « $(grep -o 'paquet docker.io[^:]*' "$EV/d1.log" | head -1) » ; docker.io $ok, conteneur toujours en marche" \
  || res FAIL 1 "docker.io" "code $r, paquet $ok, conteneur $c0 → $c1"

# ---- D2: official docker-ce system daemon ------------------------------------------------------------------------
docker rm -f existing-app >/dev/null 2>&1; apt-get purge -y -q docker.io containerd runc >/dev/null 2>&1; apt-get autoremove -y -q >/dev/null 2>&1   # lab action
rm -f /var/lib/dentalos-server/state/system-docker-before
install -d -m 755 /etc/apt/keyrings; curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
printf 'Types: deb\nURIs: https://download.docker.com/linux/ubuntu\nSuites: noble\nComponents: stable\nSigned-By: /etc/apt/keyrings/docker.asc\n' > /etc/apt/sources.list.d/docker.sources
apt-get update -q >/dev/null; apt-get install -y -q docker-ce docker-ce-cli containerd.io >/dev/null 2>&1
systemctl enable docker >/dev/null 2>&1; systemctl restart docker >/dev/null 2>&1   # lab: first start after the purge
for i in $(seq 1 30); do systemctl is-active --quiet docker && break; sleep 2; done
docker run -d --name existing-app --restart unless-stopped busybox:1.37.0 sleep 100000 >/dev/null 2>&1
c0=$(docker inspect -f '{{.State.Running}} {{.Id}}' existing-app 2>/dev/null); v0=$(dpkg-query -W -f='${Version}' docker-ce)
dentalos-server-setup --no-color --yes step 04 > "$EV/d2.log" 2>&1; r=$?
printf 'APP_ID=temoin\nAPP_KIND=witness\nAPP_USER=temoin_app\nMEMORY_MAX=512M\nCPU_QUOTA=50%%\n' > /etc/dentalos-server/apps.d/temoin.conf; chmod 644 /etc/dentalos-server/apps.d/temoin.conf
dentalos-server-setup --no-color --yes step 05 >> "$EV/d2.log" 2>&1
dentalos-server-setup --no-color --yes app add /etc/dentalos-server/apps.d/temoin.conf > "$EV/d2-app.log" 2>&1; ra=$?
c1=$(docker inspect -f '{{.State.Running}} {{.Id}}' existing-app 2>/dev/null); v1=$(dpkg-query -W -f='${Version}' docker-ce)
act=$(systemctl is-active docker); en=$(systemctl is-enabled docker)
rl=$(runuser -u temoin_app -- env XDG_RUNTIME_DIR=/run/user/$(id -u temoin_app) DOCKER_HOST=unix:///run/user/$(id -u temoin_app)/docker.sock docker info --format '{{json .SecurityOptions}}' 2>/dev/null | grep -c rootless)
[ $r = 0 ] && [ $ra = 0 ] && [ "$c0" = "$c1" ] && [ "$v0" = "$v1" ] && [ "$act" = active ] && [ "$en" = enabled ] && [ "$rl" = 1 ] \
  && res PASS 2 "Docker officiel système en service" "préservé (actif, activé, version $v1 inchangée, conteneur en marche) ; témoin sur son propre démon rootless" \
  || res FAIL 2 "Docker système" "étape=$r app=$ra conteneur $c0→$c1 version $v0→$v1 $act/$en rootless=$rl"

# ---- D3: system daemon stopped -----------------------------------------------------------------------------------
systemctl stop docker.service docker.socket >/dev/null 2>&1; rm -f /var/lib/dentalos-server/state/system-docker-before
dentalos-server-setup --no-color --yes step 04 > "$EV/d3.log" 2>&1; r=$?
en=$(systemctl is-enabled docker 2>/dev/null)
[ $r = 0 ] && [ "$en" = enabled ] && grep -q "déjà actif\|laissé tel quel" "$EV/d3.log" \
  && res PASS 3 "Docker système installé mais arrêté" "reconnu comme préexistant, jamais désactivé (is-enabled=$en)" || res FAIL 3 "Docker système arrêté" "code $r is-enabled=$en"
systemctl start docker >/dev/null 2>&1
dentalos-server-check --json > "$EV/check.json" 2>/dev/null
echo; echo "BILAN Docker : $P PASS, $F FAIL — preuves : $EV"
