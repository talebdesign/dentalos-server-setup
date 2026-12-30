#!/bin/bash
# Builds the release artefacts of DentalOS Server Setup — format « dentalos-server-setup-release/2 »
# (docs/publication.md):
#   dist/v<version>/dentalos-server-setup-<version>.tar.gz   one root folder, regular files and folders only, with
#                                                             MANIFEST.sha256 (every shipped file) and COMMIT
#   dist/v<version>/verify-release.sh                        the technician's verifier (copy of tools/verify-release.sh)
#   dist/v<version>/CHANGELOG.md
#   dist/v<version>/manifest.json                            product, version, status, commit, compatibility, and the
#                                                             name / size / SHA-256 of every distributed file
#   dist/v<version>/SHA256SUMS                               SHA-256 of the four files above
# Signatures (tools/sign-release.sh, by the maintainer only): manifest.json.sig and SHA256SUMS.sig.
# Reproducible from a CLEAN tree: same commit → same archive (modes 644/755, owner 0, commit timestamp, sorted).
# Content = publish/allowlist.txt only (explicit list); private material can never enter an archive.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -z "$(git status --porcelain)" ] || { echo "arbre de travail modifié : valider d'abord (git status)" >&2; exit 1; }
# Releases are built in the PUBLIC candidate (tools/make-public-repo.sh), so that the commit they cite exists
# publicly; the development repository (it has internal/) is refused, except for automated tests.
[ ! -d internal ] || [ "${DSS_DEV_RELEASE:-0}" = 1 ] || { echo "dépôt de développement (internal/ présent) : construire la release dans le dépôt public candidat (docs/publication.md)" >&2; exit 1; }
v=$(cat VERSION); c=$(git rev-parse HEAD); n="dentalos-server-setup-$v"; out="dist/v$v"
when=$(git log -1 --format=%ct); iso=$(date -u -d "@$when" +%Y-%m-%dT%H:%M:%SZ)
status=stable; case "$v" in *-*) status=release-candidate ;; esac
rm -rf "$out" "dist/$n"; mkdir -p "$out" "dist/$n"
# Explicit allow-list (tracked files matching publish/allowlist.txt), exported from the commit — never the work tree.
mapfile -t files < <(bash tools/publish-files.sh)
[ "${#files[@]}" -gt 0 ] || { echo "liste de publication vide" >&2; exit 1; }
git -c tar.umask=0022 archive --format=tar HEAD -- "${files[@]}" | tar -x -C "dist/$n"
echo "${c:0:12}" > "dist/$n/COMMIT"
(cd "dist/$n" && find . -type f ! -name MANIFEST.sha256 -printf '%P\n' | sort | xargs -d '\n' sha256sum > MANIFEST.sha256)
# Safety of the archive content: regular files and folders only, nothing outside the root.
[ -z "$(find "dist/$n" ! -type f ! -type d)" ] || { echo "liens ou fichiers spéciaux dans l'export : refusé" >&2; exit 1; }
tar --owner=0 --group=0 --numeric-owner --mtime="@$when" --sort=name -C dist -czf "$out/$n.tar.gz" "$n"
nfiles=$(wc -l < "dist/$n/MANIFEST.sha256"); rm -rf "dist/$n"
cp tools/verify-release.sh "$out/verify-release.sh"; cp CHANGELOG.md "$out/CHANGELOG.md"
touch -d "@$when" "$out/verify-release.sh" "$out/CHANGELOG.md"
entry() { printf '    { "name": "%s", "size": %s, "sha256": "%s" }' "$1" "$(stat -c %s "$out/$1")" "$(sha256sum "$out/$1" | cut -d' ' -f1)"; }
cat > "$out/manifest.json" <<EOF
{
  "schema": "dentalos-server-setup-release/2",
  "product": "DentalOS Server Setup",
  "version": "$v",
  "status": "$status",
  "commercially_qualified": $([ "$status" = stable ] && echo true || echo false),
  "commit": "$c",
  "build_date": "$iso",
  "repository": "https://github.com/talebdesign/dentalos-server-setup",
  "license": "Apache-2.0",
  "compatibility": { "os": "Ubuntu Server", "os_versions": ["24.04"], "architectures": ["x86_64"],
                     "handoff_version": 1, "dentalos_installer": "docs/contrat-installateurs.md#compatibilite" },
  "archive": { "file": "$n.tar.gz", "root": "$n/", "files": $nfiles },
  "files": [
$(entry "$n.tar.gz"),
$(entry verify-release.sh),
$(entry CHANGELOG.md)
  ],
  "config_schema": 1,
  "report_schema": "dentalos-server-check/1",
  "signature": { "format": "openssh-sshsig", "algorithm": "ssh-ed25519", "namespace": "dentalos-server-setup",
                 "identity": "releases@dentalos-server-setup", "signed_files": ["manifest.json", "SHA256SUMS"] },
  "installs_from_official_repositories": {
    "ubuntu": "archive.ubuntu.com",
    "docker": "download.docker.com (key 9DC858229FC7DD38854AE2D88D81803C0EBFCD88)",
    "tailscale": "pkgs.tailscale.com (key 2596A99EAAB33821893C0A79458CA832957F5868)"
  }
}
EOF
python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$out/manifest.json" 2>/dev/null || python -c 'import json,sys; json.load(open(sys.argv[1]))' "$out/manifest.json"
touch -d "@$when" "$out/manifest.json"
(cd "$out" && sha256sum "$n.tar.gz" verify-release.sh CHANGELOG.md manifest.json | sed 's/ \*/  /' > SHA256SUMS)
echo "$out : $n.tar.gz ($(cut -d' ' -f1 "$out/SHA256SUMS" | head -n 1)) — $status — commit ${c:0:12}"
echo "Signature (détenteur de la clé uniquement) : bash tools/sign-release.sh $out <chemin de la clé privée>"
