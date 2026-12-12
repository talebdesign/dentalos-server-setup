#!/bin/bash
# Prints the tracked files allowed for publication (publish/allowlist.txt), one per line, sorted.
#   bash tools/publish-files.sh            allowed files
#   bash tools/publish-files.sh --excluded tracked files that will NOT be published (for the audit)
# A glob never crosses a « / »: « docs/*.md » does not publish docs/sub/x.md (new folders must be listed explicitly).
set -euo pipefail
cd "$(dirname "$0")/.."
mapfile -t globs < <(grep -vE '^\s*(#|$)' publish/allowlist.txt)
depth() { local x=${1//[!\/]/}; echo "${#x}"; }
allowed() { local f=$1 g; for g in "${globs[@]}"; do [[ "$f" == $g ]] && [ "$(depth "$f")" = "$(depth "$g")" ] && return 0; done; return 1; }
want=1; [ "${1:-}" = --excluded ] && want=0
git ls-files | LC_ALL=C sort | while IFS= read -r f; do
  case "$f" in internal/* | */.env | .env | *.key | *.pem | *private*) [ $want = 1 ] || echo "$f"; continue ;; esac
  if allowed "$f"; then [ $want = 0 ] || echo "$f"; else [ $want = 1 ] || echo "$f"; fi
done
