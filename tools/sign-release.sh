#!/bin/bash
# Signs a release (format dentalos-server-setup-release/2): manifest.json → manifest.json.sig, SHA256SUMS →
# SHA256SUMS.sig (OpenSSH « sshsig », namespace « dentalos-server-setup »).
# Run ONLY by the maintainer who holds the private key, on his own workstation (Git Bash or Linux). The passphrase
# is typed into ssh-keygen itself; the private key is never copied, read by another program, or placed in a repository.
#   bash tools/sign-release.sh dist/v<version> <path of the private key>
# Afterwards the release is verified exactly as a technician would (tools/verify-release.sh) with keys/allowed_signers.
set -euo pipefail
dir=${1:?usage: sign-release.sh <dist/v…> <private key>}; key=${2:?usage: sign-release.sh <dist/v…> <private key>}
cd "$(dirname "$0")/.."
for f in manifest.json SHA256SUMS; do [ -f "$dir/$f" ] || { echo "$dir/$f introuvable (tools/make-release.sh)" >&2; exit 1; }; done
case "$(realpath "$key")" in "$(realpath .)"/*) echo "la clé privée est DANS le dépôt : refusé (la garder hors de tout dépôt)" >&2; exit 1 ;; esac
(cd "$dir" && sha256sum -c --quiet SHA256SUMS)
signers=$(realpath "${DSS_ALLOWED_SIGNERS:-keys/allowed_signers}")
grep -qvE '^\s*(#|$)' "$signers" || { echo "$signers ne contient aucune clé publique : ajouter d'abord la ligne de tools/new-signing-key.sh" >&2; exit 1; }
rm -f "$dir/manifest.json.sig" "$dir/SHA256SUMS.sig"
ssh-keygen -Y sign -f "$key" -n dentalos-server-setup "$dir/manifest.json"
ssh-keygen -Y sign -f "$key" -n dentalos-server-setup "$dir/SHA256SUMS"
# Fingerprint of the key actually used (works during a rotation, when allowed_signers lists two keys).
[ -f "$key.pub" ] || { echo "$key.pub (clé publique) introuvable à côté de la clé privée" >&2; exit 1; }
fpr=$(ssh-keygen -lf "$key.pub" | awk '{ print $2 }')
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cp "$dir"/* "$tmp/"; cp "$signers" "$tmp/allowed_signers"
if (cd "$tmp" && bash verify-release.sh --fingerprint "$fpr" --expect-version "$(sed -n 's/.*"version": "\(.*\)".*/\1/p' manifest.json | head -n 1)" >/dev/null); then
  echo "signé et vérifié comme un technicien : $dir/{manifest.json.sig,SHA256SUMS.sig} (clé $fpr)"
else rm -f "$dir/manifest.json.sig" "$dir/SHA256SUMS.sig"; echo "la vérification a échoué : signatures supprimées" >&2; exit 1; fi
