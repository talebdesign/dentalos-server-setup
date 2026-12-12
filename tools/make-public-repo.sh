#!/bin/bash
# Builds the PUBLIC repository candidate of DentalOS Server Setup from the current commit, with a FRESH history (one
# commit): the development history stays private. Content = the EXPLICIT list publish/allowlist.txt (never a full
# copy followed by exclusions). Nothing is pushed and no remote is configured: publication is a separate decision.
#   bash tools/make-public-repo.sh <target folder, outside this repository>
set -euo pipefail
dst=${1:?usage: make-public-repo.sh <target folder>}
cd "$(dirname "$0")/.."
[ -z "$(git status --porcelain)" ] || { echo "arbre de travail modifié : valider d'abord" >&2; exit 1; }
[ ! -e "$dst" ] || { echo "$dst existe déjà : refusé" >&2; exit 1; }
v=$(cat VERSION); src=$(git rev-parse --short=12 HEAD)
mapfile -t files < <(bash tools/publish-files.sh)
mkdir -p "$dst"; git -c tar.umask=0022 archive --format=tar HEAD -- "${files[@]}" | tar -x -C "$dst"
[ ! -d "$dst/internal" ] || { echo "internal/ exporté : refusé" >&2; exit 1; }
cd "$dst"
git init -q -b main
# Public commit identity: the maintainer's name and GitHub's no-reply address (never a personal e-mail address),
# overridable with PUBLIC_GIT_NAME / PUBLIC_GIT_EMAIL.
git config user.name "${PUBLIC_GIT_NAME:-Abdelilah Taleb}"
git config user.email "${PUBLIC_GIT_EMAIL:-talebdesign@users.noreply.github.com}"
git add -A
git commit -q -m "DentalOS Server Setup $v — initial public release candidate

Server preparation tool for Ubuntu Server 24.04 LTS (layers 1 and 2: common system and isolated application
environments). Apache-2.0. « DentalOS Local » and « DentalOS » are trademarks: see NOTICE."
git tag -a "v$v" -m "DentalOS Server Setup $v (release candidate)"
echo "dépôt public prêt : $dst (main, tag v$v, 1 commit $(git rev-parse --short=12 HEAD)) — rien n'a été poussé, aucun dépôt distant configuré"
echo "Release (dans CE dossier, pour que le commit cité existe publiquement) : cd \"$dst\" && bash tools/make-release.sh"
