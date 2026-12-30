#!/bin/bash
# DentalOS Server Setup — release signature and distribution tests. LAB KEYS ONLY: generated here, in a temporary
# folder, deleted at the end; never an official key. Runs on Linux (and Git Bash), as an ordinary user.
#   bash tests/release/run.sh
# Builds a test release with tools/make-release.sh logic applied to a temporary copy, signs it with a lab key, then
# checks that tools/verify-release.sh accepts the authentic release and REFUSES every altered one with the right code.
set -u
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd)
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
PASS=0 FAIL=0
NS=dentalos-server-setup; ID=releases@dentalos-server-setup

key() { ssh-keygen -q -t ed25519 -N '' -C "LAB ONLY - $1" -f "$W/$1"; printf '%s namespaces="%s" %s\n' "${3:-$ID}" "${2:-$NS}" "$(cut -d' ' -f1,2 "$W/$1.pub")" > "$W/$1.signers"; }
fpr() { awk '{ print $(NF-1), $NF }' "$W/$1.signers" | ssh-keygen -lf - | awk '{ print $2 }'; }
sign() { rm -f "$2.sig"; ssh-keygen -Y sign -f "$W/$1" -n "${3:-$NS}" "$2" >/dev/null 2>&1; }

# ---- a release of the current commit, built in a temporary clone (the work tree may be dirty) ----------------
git clone -q "$ROOT" "$W/src" 2>/dev/null || { echo "clonage impossible"; exit 1; }
(cd "$W/src" && git -c user.name=lab -c user.email=lab@example.invalid commit -q --allow-empty -m lab >/dev/null; DSS_DEV_RELEASE=1 bash tools/make-release.sh >/dev/null) || { echo "make-release a échoué"; exit 1; }
REL=$(ls -d "$W/src/dist/"v*); V=$(cat "$W/src/VERSION")
key lab; key other; key wrongns other-namespace; key wrongid "$NS" attacker@example.invalid
sign lab "$REL/manifest.json"; sign lab "$REL/SHA256SUMS"
cp "$W/lab.signers" "$REL/allowed_signers"

fresh() { rm -rf "$W/t"; mkdir "$W/t"; cp "$REL"/* "$W/t/"; cd "$W/t"; }
run() { # <name> <expected code> <command…>
  local name=$1 want=$2 rc out; shift 2
  out=$("$@" 2>&1); rc=$?
  if [ "$rc" = "$want" ]; then PASS=$((PASS + 1)); printf 'ok   %-46s code %s\n' "$name" "$rc"
  else FAIL=$((FAIL + 1)); printf 'FAIL %-46s code %s (attendu %s)\n%s\n' "$name" "$rc" "$want" "$(printf '%s\n' "$out" | tail -n 4 | sed 's/^/     | /')"; fi
  cd "$W"
}
VR() { local e=(--expect-version "$V"); for a in "$@"; do [ "$a" = --expect-version ] && e=(); done; [ "${1:-}" = NOEXP ] && { e=(); shift; }; bash verify-release.sh --fingerprint "$(fpr lab)" "${e[@]}" "$@"; }

fresh; run "archive authentique, signature valide" 0 VR --expect-version "$V"
fresh; run "sans --expect-version" 2 VR NOEXP
fresh; echo x >> "dentalos-server-setup-$V.tar.gz"; run "archive modifiée" 23 VR
# The status is inverted (release-candidate ↔ stable), so the falsification changes the manifest for every version.
fresh; sed -i -E 's/"status": "stable"/"status": "@rc@"/; s/"status": "release-candidate"/"status": "stable"/; s/"status": "@rc@"/"status": "release-candidate"/' manifest.json; run "manifeste modifié (statut falsifié)" 22 VR
# commercially_qualified follows the status: true for a stable version, false for a -rc one.
fresh; q=false; case "$V" in *-*) ;; *) q=true ;; esac
run "commercially_qualified = $q (version $V)" 0 grep -q "\"commercially_qualified\": $q," manifest.json
fresh; printf 'AAAA' >> manifest.json.sig; sed -i '3s/./B/' SHA256SUMS.sig; run "signature corrompue" 22 VR
fresh; cp "$W/other.signers" allowed_signers; run "mauvaise clé publique (empreinte officielle)" 21 VR
fresh; cp "$W/other.signers" allowed_signers; run "mauvaise clé + son empreinte (attaquant)" 22 bash verify-release.sh --expect-version "$V" --fingerprint "$(fpr other)"
# Forged allowed_signers line: attacker's key FIRST, official key appended (ssh-keygen trusts the first one).
fresh; printf '%s namespaces="%s" %s %s\n' "$ID" "$NS" "$(cut -d' ' -f1,2 "$W/other.pub")" "$(cut -d' ' -f1,2 "$W/lab.pub")" > allowed_signers
sign other manifest.json; sign other SHA256SUMS; run "ligne forgée : clé de l'attaquant + clé officielle" 21 VR
fresh; run "empreinte officielle incorrecte" 21 bash verify-release.sh --expect-version "$V" --fingerprint "$(fpr other)"
fresh; sign lab manifest.json other-namespace; run "namespace incorrect" 22 VR
fresh; cp "$W/wrongid.signers" allowed_signers; run "signataire incorrect (identité)" 21 bash verify-release.sh --expect-version "$V" --fingerprint "$(fpr wrongid)"
fresh; rm -f SHA256SUMS.sig; run "fichier manquant (signature)" 20 VR
fresh; rm -f verify-release.sh.x; rm -f CHANGELOG.md; cp "$REL/verify-release.sh" .; run "fichier manquant (CHANGELOG.md)" 23 VR
fresh; head -c 20000 "dentalos-server-setup-$V.tar.gz" > t && mv t "dentalos-server-setup-$V.tar.gz"; run "archive incomplète (tronquée)" 23 VR
fresh; gzip -c /etc/hostname > "dentalos-server-setup-$V.tar.gz" 2>/dev/null || echo autre > "dentalos-server-setup-$V.tar.gz"; run "substitution par une autre archive" 23 VR
fresh; run "version ancienne présentée comme récente" 24 VR --expect-version 9.9.9
fresh; run "sans empreinte officielle" 2 bash verify-release.sh --expect-version "$V"

# An archive with dangerous entries, CORRECTLY signed (stolen key or packaging bug): still refused before extraction.
evil() { # <kind>
  fresh; local d="$W/evil"; rm -rf "$d"; mkdir -p "$d/dentalos-server-setup-$V"
  echo hi > "$d/dentalos-server-setup-$V/a"
  case "$1" in
    symlink) ln -s /etc/passwd "$d/dentalos-server-setup-$V/link"; tar -C "$d" -czf "dentalos-server-setup-$V.tar.gz" "dentalos-server-setup-$V" ;;
    dotdot) tar -C "$d" -czf "dentalos-server-setup-$V.tar.gz" "dentalos-server-setup-$V/a" --transform 's,^dentalos-server-setup-[^/]*/a,dentalos-server-setup-'"$V"'/../../evil,' ;;
    outside) echo x > "$d/outside"; tar -C "$d" -czf "dentalos-server-setup-$V.tar.gz" "dentalos-server-setup-$V" outside ;;
  esac
  cat > "$W/remanifest.py" <<'PY'
import json, hashlib, os
m = json.load(open("manifest.json"))
for f in m["files"]:
    f["size"] = os.path.getsize(f["name"]); f["sha256"] = hashlib.sha256(open(f["name"], "rb").read()).hexdigest()
json.dump(m, open("manifest.json", "w"), indent=2)
PY
  python3 "$W/remanifest.py" 2>/dev/null || python "$W/remanifest.py"
  sha256sum "dentalos-server-setup-$V.tar.gz" verify-release.sh CHANGELOG.md manifest.json > SHA256SUMS
  rm -f manifest.json.sig SHA256SUMS.sig; sign lab manifest.json; sign lab SHA256SUMS
}
evil symlink; run "archive signée contenant un lien symbolique" 25 VR
evil dotdot; run "archive signée contenant ../" 25 VR
evil outside; run "archive signée avec un fichier hors racine" 25 VR

fresh; mkdir "dentalos-server-setup-$V"; run "destination déjà existante" 26 VR
fresh; if command -v unshare >/dev/null && unshare --user --map-current-user --net true 2>/dev/null; then run "vérification sans réseau (unshare --net)" 0 unshare --user --map-current-user --net bash verify-release.sh --expect-version "$V" --fingerprint "$(fpr lab)"
else echo "skip vérification sans réseau (unshare indisponible) — la vérification n'utilise aucun accès réseau"; fi
fresh; [ "$(id -u)" -eq 0 ] && run "refus en root" 2 VR

echo; echo "résultat : $PASS réussi(s), $FAIL échec(s)"
[ $FAIL -eq 0 ]
