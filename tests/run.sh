#!/bin/bash
# DentalOS Server Setup — unit tests (no root, no real system change). Runs under Linux bash or Git Bash.
#   bash tests/run.sh            all tests
#   bash tests/run.sh <pattern>  tests whose name matches
# Each test gets a fresh fake system root (DSS_SYSROOT) and STUBBED commands (tests/.tmp/stubs first on PATH):
# every stub logs its call to $DSS_TEST_LOG and prints tests/.tmp/<test>/out/<command> when present.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/.." && pwd)
TMP="$HERE/.tmp/run.$$"; rm -rf "$TMP"; mkdir -p "$TMP"
PASS=0 FAIL=0 FAILED=()
FILTER=${1:-}

# ---- stubs ----------------------------------------------------------------------------------------------------
STUBS="$TMP/stubs"; mkdir -p "$STUBS"
for c in useradd usermod passwd chpasswd loginctl systemctl systemd-run ss ip ufw sshd apt-get dpkg dpkg-query timedatectl \
         lsblk findmnt blkid runuser docker tailscale chattr lsattr mount modprobe modinfo apparmor_parser hostname \
         curl gpg visudo iptables ip6tables journalctl hwclock smartctl systemd-detect-virt groupadd flock install \
         parted mkfs.ext4 udevadm fail2ban-client getcap sudo nproc unattended-upgrade chown; do
  cat > "$STUBS/$c" <<'EOF'
#!/bin/bash
n=$(basename "$0")
printf '%s %s\n' "$n" "$*" >> "${DSS_TEST_LOG:-/dev/null}"
o="${STUB_OUT:-/nonexistent}/$n"
[ -f "$o.$1" ] && { cat "$o.$1"; exit "$(cat "${STUB_OUT}/rc.$n" 2>/dev/null || echo 0)"; }
[ -f "$o" ] && cat "$o"
exit "$(cat "${STUB_OUT:-/nonexistent}/rc.$n" 2>/dev/null || echo 0)"
EOF
  chmod +x "$STUBS/$c"
done
# flock / install must behave (lock fd, directory creation inside the sysroot).
cat > "$STUBS/flock" <<'EOF'
#!/bin/bash
printf 'flock %s\n' "$*" >> "${DSS_TEST_LOG:-/dev/null}"; exit "$(cat "${STUB_OUT:-/x}/rc.flock" 2>/dev/null || echo 0)"
EOF
cat > "$STUBS/install" <<'EOF'
#!/bin/bash
printf 'install %s\n' "$*" >> "${DSS_TEST_LOG:-/dev/null}"
a=(); d=0; while [ $# -gt 0 ]; do case "$1" in -d) d=1 ;; -m|-o|-g) shift ;; *) a+=("$1") ;; esac; shift; done
if [ $d = 1 ]; then mkdir -p "${a[@]}"; else cp "${a[0]}" "${a[1]}"; fi
EOF
# getent / id read the fake /etc/passwd and /etc/group.
cat > "$STUBS/getent" <<'EOF'
#!/bin/bash
db=$1; shift; f="$DSS_SYSROOT/etc/$db"; [ -f "$f" ] || exit 2
if [ $# -eq 0 ]; then cat "$f"; exit 0; fi
grep -E "^$1:" "$f" || exit 2
EOF
cat > "$STUBS/id" <<'EOF'
#!/bin/bash
pw="$DSS_SYSROOT/etc/passwd"; gr="$DSS_SYSROOT/etc/group"
case "$1" in
  -u) [ -n "${2:-}" ] && { awk -F: -v u="$2" '$1 == u { print $3; f = 1 } END { exit !f }' "$pw"; exit; }; echo "${DSS_FAKE_UID:-0}" ;;
  -g) awk -F: -v u="$2" '$1 == u { print $4; f = 1 } END { exit !f }' "$pw" ;;
  -Gn|-nG) awk -F: -v u="$2" '{ n = split($4, m, ","); for (i = 1; i <= n; i++) if (m[i] == u) printf "%s ", $1 } END { print "" }' "$gr" ;;
  -un) echo root ;;
  *) echo "uid=0(root)" ;;
esac
EOF
chmod +x "$STUBS"/*

# ---- framework ---------------------------------------------------------------------------------------------------
new_root() { # fresh fake system for one test
  T="$TMP/$1"; R="$T/root"; mkdir -p "$R/etc" "$R/proc/sys/kernel" "$R/proc/sys/user" "$R/run" "$R/var/lib" "$T/out"
  printf 'root:x:0:0:root:/root:/bin/bash\n' > "$R/etc/passwd"; printf 'sudo:x:27:\n' > "$R/etc/group"
  : > "$R/etc/subuid"; : > "$R/etc/subgid"
  printf 'ID=ubuntu\nVERSION_ID="24.04"\nVERSION_CODENAME=noble\nPRETTY_NAME="Ubuntu 24.04.3 LTS"\n' > "$R/etc/os-release"
  export DSS_SYSROOT=$R DSS_STUBS=$STUBS DSS_FAKE_UID=0 STUB_OUT="$T/out" DSS_TEST_LOG="$T/calls.log" NO_COLOR=1
  export PATH="$STUBS:$ORIG_PATH"
  : > "$DSS_TEST_LOG"
}
ORIG_PATH=$PATH
load_libs() { # sources the tool's libraries into the current (sub)shell
  export DSS_HOME=$ROOT
  . "$ROOT/lib/common.sh"; . "$ROOT/lib/config.sh"; . "$ROOT/lib/registry.sh"
  local f; for f in "$ROOT"/steps/*.sh; do . "$f"; done
  . "$ROOT/lib/app.sh"; . "$ROOT/lib/access.sh"; . "$ROOT/lib/witness.sh"
}
add_user() { # <name> <uid> [home]
  local h=${3:-/home/$1}; printf '%s:x:%s:%s::%s:/bin/bash\n' "$1" "$2" "$2" "$h" >> "$DSS_SYSROOT/etc/passwd"; mkdir -p "$DSS_SYSROOT$h"
}
run_test() { # <name> <function>
  [ -z "$FILTER" ] || [[ "$1" == *$FILTER* ]] || return 0
  local out rc
  out=$( (new_root "$1"; "$2") 2>&1 ); rc=$?
  if [ $rc -eq 0 ]; then PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"
  else FAIL=$((FAIL + 1)); FAILED+=("$1"); printf 'FAIL %s\n%s\n' "$1" "$(printf '%s\n' "$out" | tail -n 25 | sed 's/^/     | /')"; fi
}
assert() { if eval "$1"; then :; else echo "assertion échouée : $1 ${2:-}"; return 1; fi; }
json_valid() { if command -v node >/dev/null 2>&1; then node -e 'JSON.parse(require("fs").readFileSync(0, "utf8"))' 2>&1; else python3 -c "import json,sys; json.load(sys.stdin)" 2>&1; fi; }

. "$HERE/unit/cases.sh"

echo
echo "résultat : $PASS réussi(s), $FAIL échec(s)"
[ $FAIL -eq 0 ] || { printf '  - %s\n' "${FAILED[@]}"; exit 1; }
