# DentalOS Server Setup — witness application (tests of coexistence, fictitious data). SOURCED.
# witness_deploy <id>: copies tests/witness-app/compose.yaml into the account and starts it on ITS daemon
# (+53 on the loopback, +54 on the LAN address when exposed). witness_remove <id>: stops THAT project only.

# shellcheck shell=bash
witness_deploy() {
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  [ "$R_APP_KIND" = witness ] || die "$1 n'est pas une application témoin (APP_KIND=witness)"
  local dir="$R_HOME/witness" lan=${R_BIND_ADDRESSES%%,*}
  [ "$DSS_DRY_RUN" = 1 ] && { act "déployer l'application témoin $1" true; return 0; }
  dss_as_user "$R_APP_USER" mkdir -p "$dir"
  dss_as_user "$R_APP_USER" sh -c "cat > '$dir/compose.yaml'" < "$DSS_HOME/tests/witness-app/compose.yaml"
  dss_as_user "$R_APP_USER" sh -c "cat > '$dir/.env'" <<ENV
WITNESS_PROJECT=${R_APP_ID//-/_}
WITNESS_ID=$R_APP_ID
WITNESS_IMAGE=$DSS_SELFTEST_IMAGE
WITNESS_PORT_LOCAL=$((R_PORT_BASE + 53))
WITNESS_PORT_LAN=$((R_PORT_BASE + 54))
WITNESS_BIND_LAN=${lan:-127.0.0.1}
ENV
  act "démarrer l'application témoin $1" dss_as_user "$R_APP_USER" docker compose --project-directory "$dir" -f "$dir/compose.yaml" up -d --quiet-pull
  local i; for i in $(seq 1 20); do curl -s --max-time 2 "http://127.0.0.1:$((R_PORT_BASE + 53))/" | grep -q "witness $1" && { say "témoin $1 : http://127.0.0.1:$((R_PORT_BASE + 53))/ répond"; return 0; }; sleep 1; done
  die "témoin $1 : aucune réponse sur 127.0.0.1:$((R_PORT_BASE + 53))"
}
witness_remove() {
  dss_reg_load "$1" || usage_die "application inconnue : $1"
  [ "$R_APP_KIND" = witness ] || die "$1 n'est pas une application témoin"
  act "arrêter l'application témoin $1 (son projet seulement, volumes compris)" dss_as_user "$R_APP_USER" docker compose --project-directory "$R_HOME/witness" -f "$R_HOME/witness/compose.yaml" down -v --timeout 5
}
