# Step 05 — Docker Compose V2. SOURCED.
# docker-compose-plugin comes from Docker's repository (step 04). Minimum 2.24.4: the DentalOS Local compose
# files use the merge tags !reset / !override (deploy/installer/lib/preflight.sh, PF_COMPOSE_MIN).
# Self-test per application (app_compose_selftest): a throw-away project `dss-selftest` on the application's own
# daemon — one container, one network, one named volume, one port on 127.0.0.1 (last port of its block) — then
# removal of THAT project only (never prune). No application compose file is read or modified.

# shellcheck shell=bash
step_05_title() { echo "Installation de Docker Compose"; }
DSS_COMPOSE_MIN=2.24.4
DSS_SELFTEST_IMAGE=${DSS_SELFTEST_IMAGE:-busybox:1.37.0}

dss_version_ge() { # <version> <minimum>
  local a b; a=$(printf '%s' "$1" | sed -nE 's/^[^0-9]*([0-9]+)\.([0-9]+)(\.([0-9]+))?.*/\1 \2 \4/p'); [ -n "$a" ] || return 1
  b=$(printf '%s' "$2" | sed -nE 's/^[^0-9]*([0-9]+)\.([0-9]+)(\.([0-9]+))?.*/\1 \2 \4/p')
  set -- $a; local x1=$1 x2=$2 x3=${3:-0}; set -- $b; local y1=$1 y2=$2 y3=${3:-0}
  [ "$x1" -gt "$y1" ] && return 0; [ "$x1" -lt "$y1" ] && return 1
  [ "$x2" -gt "$y2" ] && return 0; [ "$x2" -lt "$y2" ] && return 1
  [ "$x3" -ge "$y3" ]
}
dss_compose_version() { docker compose version --short 2>/dev/null | head -n 1; }

step_05_apply() {
  dss_pkg_installed docker-compose-plugin || act "installer docker-compose-plugin" dss_apt_env apt-get install -y -q --no-upgrade docker-compose-plugin
  local v; v=$(dss_compose_version)
  [ "$DSS_DRY_RUN" = 1 ] || [ -n "$v" ] || die "docker compose introuvable après installation"
  [ "$DSS_DRY_RUN" = 1 ] || dss_version_ge "$v" "$DSS_COMPOSE_MIN" || die "Docker Compose $v < $DSS_COMPOSE_MIN (DentalOS Local) : mettre à jour docker-compose-plugin (étape 02, politique full)"
  local id; for id in $(dss_reg_ids); do dss_reg_load "$id" && app_compose_selftest; done
}

app_compose_selftest() { # registry in R_*
  local u=$R_APP_USER port=$((R_PORT_BASE + 99)) dir="$R_HOME/.cache/dentalos-server-setup/selftest"
  if [ "$DSS_DRY_RUN" = 1 ]; then act "autotest Compose de $R_APP_ID (projet dss-selftest, 127.0.0.1:$port)" true; return 0; fi
  dss_as_user "$u" mkdir -p "$dir"
  dss_as_user "$u" sh -c "cat > '$dir/compose.yaml'" <<EOF
# Server Setup self-test (removed right after): container + network + named volume + loopback port.
name: dss-selftest
services:
  web:
    image: $DSS_SELFTEST_IMAGE
    command: ["sh", "-c", "echo dss-selftest-ok > /data/index.html && httpd -f -p 8080 -h /data"]
    ports: ["127.0.0.1:$port:8080"]
    volumes: ["data:/data"]
    networks: [selftest]
    mem_limit: 64m
    pids_limit: 64
volumes: { data: {} }
networks: { selftest: {} }
EOF
  local ok=0 out i
  if dss_as_user "$u" docker compose -f "$dir/compose.yaml" up -d --quiet-pull >/dev/null 2>&1; then
    for i in $(seq 1 20); do out=$(curl -s --max-time 2 "http://127.0.0.1:$port/" 2>/dev/null); [ "$out" = dss-selftest-ok ] && { ok=1; break; }; sleep 1; done
  fi
  local nets vols
  nets=$(dss_as_user "$u" docker network ls --format '{{.Name}}' 2>/dev/null | grep -c '^dss-selftest_selftest$' || true)
  vols=$(dss_as_user "$u" docker volume ls --format '{{.Name}}' 2>/dev/null | grep -c '^dss-selftest_data$' || true)
  dss_as_user "$u" docker compose -f "$dir/compose.yaml" down -v --timeout 5 >/dev/null 2>&1 || true
  dss_as_user "$u" rm -f "$dir/compose.yaml"
  local st=FAIL; [ "$ok" = 1 ] && [ "$nets" = 1 ] && [ "$vols" = 1 ] && st=OK
  mkdir -p "$(dss_path "$DSS_VAR/state")"
  printf '%s %s network=%s volume=%s http=%s\n' "$st" "$(dss_now)" "$nets" "$vols" "$ok" > "$(dss_path "$DSS_VAR/state/selftest-$R_APP_ID")"
  [ "$st" = OK ] && say "autotest Compose de $R_APP_ID : conteneur, réseau, volume et port 127.0.0.1:$port OK" \
    || warn "autotest Compose de $R_APP_ID en échec (réseau=$nets volume=$vols http=$ok ; image $DSS_SELFTEST_IMAGE joignable ?)"
}

step_05_check() {
  local v; v=$(dss_compose_version)
  if [ -z "$v" ]; then chk 05 compose block FAIL "docker compose absent"
  elif dss_version_ge "$v" "$DSS_COMPOSE_MIN"; then chk 05 compose block OK "Docker Compose $v (≥ $DSS_COMPOSE_MIN, installateur DentalOS)"
  else chk 05 compose block FAIL "Docker Compose $v < $DSS_COMPOSE_MIN"; fi
  if docker buildx version >/dev/null 2>&1; then chk 05 buildx block OK "$(docker buildx version 2>/dev/null | awk '{ print $1, $2 }')"
  else chk 05 buildx block FAIL "docker buildx absent (constructions DentalOS)"; fi
  local id st
  for id in $(dss_reg_ids); do
    dss_reg_load "$id" || continue
    st=$(cat "$(dss_path "$DSS_VAR/state/selftest-$id")" 2>/dev/null)
    case "$st" in OK*) chk 05 "$id:selftest" reco OK "autotest Compose réussi (${st#OK })" ;;
      FAIL*) chk 05 "$id:selftest" reco FAIL "autotest Compose en échec (${st#FAIL })" ;;
      *) chk 05 "$id:selftest" reco WARN "autotest Compose jamais exécuté (dentalos-server-setup app verify $id --selftest)" ;; esac
  done
}
