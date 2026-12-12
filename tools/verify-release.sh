#!/bin/bash
# DentalOS Server Setup — release verifier (published with every release, covered by the signed SHA256SUMS and
# manifest.json). Run as an ORDINARY user (not root), in the folder holding the downloaded release files:
#
#   bash verify-release.sh --fingerprint SHA256:<official fingerprint> --expect-version <version>
#
# The official fingerprint comes from an INDEPENDENT channel (dentaloslocal.com, the technician manual), never from
# the downloaded files. Every check must pass; the first failure stops with an explicit message and a non-zero code.
# Nothing is executed from the archive; it is extracted only after all checks, into ./dentalos-server-setup-<version>/.
# Works offline (no network access is needed once the files are downloaded).
#
# Exit codes: 0 verified and extracted · 2 usage · 20 missing file · 21 public key / fingerprint · 22 signature ·
# 23 checksum · 24 manifest content · 25 unsafe archive · 26 destination already exists
set -uo pipefail
LC_ALL=C
NS=dentalos-server-setup
ID=releases@dentalos-server-setup
FPR="" EXPECT="" SIGNERS=allowed_signers
fail() { printf '\n*** ÉCHEC DE LA VÉRIFICATION : %s\n*** NE PAS UTILISER CES FICHIERS. Supprimer le dossier, retélécharger ; si l'\''échec persiste, signaler (SECURITY.md).\n' "$2" >&2; exit "$1"; }
ok() { printf '  [OK] %s\n' "$*"; }
while [ $# -gt 0 ]; do
  case "$1" in
    --fingerprint) FPR=${2:-}; shift 2 ;;
    --expect-version) EXPECT=${2:-}; shift 2 ;;
    --allowed-signers) SIGNERS=${2:-}; shift 2 ;;
    -h | --help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "argument inconnu : $1 (--help)" >&2; exit 2 ;;
  esac
done
[ "$(id -u)" -ne 0 ] || { echo "à lancer SANS sudo (compte ordinaire) : la vérification et l'extraction n'ont pas besoin de root" >&2; exit 2; }
[ -n "$EXPECT" ] || { echo "--expect-version <version> obligatoire : la version que vous avez choisi d'installer (une version ancienne authentique ne doit pas passer pour la dernière)" >&2; exit 2; }
[[ "$FPR" =~ ^SHA256:[A-Za-z0-9+/]{43}$ ]] || { echo "--fingerprint SHA256:… obligatoire : l'empreinte OFFICIELLE de la clé, obtenue par un canal indépendant (site dentaloslocal.com, manuel technicien)" >&2; exit 2; }
for t in ssh-keygen sha256sum tar; do command -v "$t" >/dev/null || fail 20 "outil absent : $t"; done
PY=$(command -v python3 2>/dev/null || command -v python 2>/dev/null) || fail 20 "outil absent : python3"
"$PY" -c 'import json' 2>/dev/null || PY=$(command -v python) || fail 20 "outil absent : python3"

echo "1. Fichiers"
for f in "$SIGNERS" manifest.json manifest.json.sig SHA256SUMS SHA256SUMS.sig; do [ -s "$f" ] || fail 20 "fichier manquant ou vide : $f"; done
ok "allowed_signers, manifest.json(.sig), SHA256SUMS(.sig) présents"

echo "2. Clé publique"
# Only a line of EXACTLY this form is considered: « <identity> namespaces="<ns>" ssh-ed25519 <one key blob> »
# (nothing after the key: a line with a second key would make ssh-keygen trust the first one while a naive
# fingerprint check looks at the last one). The trusted file is rebuilt from this template and the matching blob;
# during a planned rotation the file lists two such lines and only the one with the official fingerprint is kept.
TRUST=$(mktemp); trap 'rm -f "$TRUST"' EXIT
LINE_RE="^$ID namespaces=\"$NS\" ssh-ed25519 ([A-Za-z0-9+/]+={0,2})$"
while IFS= read -r line || [ -n "$line" ]; do
  line=${line%$'\r'}
  case "$line" in '' | '#'*) continue ;; esac
  [[ "$line" =~ $LINE_RE ]] || continue
  blob=${BASH_REMATCH[1]}
  [ "$(printf 'ssh-ed25519 %s\n' "$blob" | ssh-keygen -lf - 2>/dev/null | awk '{ print $2 }')" = "$FPR" ] || continue
  printf '%s namespaces="%s" ssh-ed25519 %s\n' "$ID" "$NS" "$blob" > "$TRUST"
done < "$SIGNERS"
[ -s "$TRUST" ] || fail 21 "aucune ligne de $SIGNERS de la forme « $ID namespaces=\"$NS\" ssh-ed25519 <clé> » n'a l'empreinte officielle $FPR"
SIGNERS=$TRUST
ok "empreinte de la clé = empreinte officielle ($FPR)"

echo "3. Signatures"
# Defence in depth: the key ssh-keygen reports as the signer must itself have the official fingerprint.
sigcheck() { # <file>
  local out; out=$(ssh-keygen -Y verify -f "$SIGNERS" -I "$ID" -n "$NS" -s "$1.sig" < "$1" 2>&1) || return 1
  printf '%s\n' "$out" | grep -q "^Good \"$NS\" signature for $ID with ED25519 key $FPR\$"
}
sigcheck manifest.json || fail 22 "signature de manifest.json invalide (ou signée par une autre clé que la clé officielle)"
ok "manifest.json signé par $ID ($FPR)"
sigcheck SHA256SUMS || fail 22 "signature de SHA256SUMS invalide (ou signée par une autre clé que la clé officielle)"
ok "SHA256SUMS signé par $ID ($FPR)"

echo "4. Empreintes"
sha256sum -c --strict SHA256SUMS >/dev/null 2>&1 || fail 23 "empreinte SHA-256 incorrecte ou fichier manquant : $(sha256sum -c SHA256SUMS 2>&1 | grep -v ': OK$' | head -n 3 | tr '\n' ' ')"
ok "toutes les empreintes de SHA256SUMS"

echo "5. Manifeste (authentifié, comparé aux fichiers)"
info=$("$PY" - "$EXPECT" <<'PY'
import json, sys, os, hashlib
exp = sys.argv[1]
try:
    m = json.load(open("manifest.json"))
except Exception as e:
    print("ERR manifeste illisible"); sys.exit(0)
if m.get("schema") != "dentalos-server-setup-release/2" or m.get("product") != "DentalOS Server Setup":
    print("ERR format ou produit inattendu"); sys.exit(0)
if exp and m.get("version") != exp:
    print(f"ERR version {m.get('version')} ≠ version attendue {exp} (version ancienne présentée comme récente ?)"); sys.exit(0)
names = set()
for f in m.get("files", []):
    n = f.get("name", "")
    if "/" in n or n.startswith(".") or not n: print(f"ERR nom de fichier suspect : {n}"); sys.exit(0)
    if not os.path.isfile(n): print(f"ERR fichier listé absent : {n}"); sys.exit(0)
    if os.path.getsize(n) != f.get("size"): print(f"ERR taille de {n} ≠ manifeste"); sys.exit(0)
    if hashlib.sha256(open(n, "rb").read()).hexdigest() != f.get("sha256"): print(f"ERR empreinte de {n} ≠ manifeste"); sys.exit(0)
    names.add(n)
a = m.get("archive", {}).get("file")
if a not in names: print("ERR archive absente du manifeste"); sys.exit(0)
print("OK", m["version"], m.get("status"), m.get("commit", "")[:12], m.get("build_date"), a, m.get("archive", {}).get("root"))
PY
)
case "$info" in OK\ *) ;; *) fail 24 "${info#ERR }" ;; esac
read -r _ VER STATUS COMMIT BUILT ARCHIVE ROOT <<< "$info"
ok "DentalOS Server Setup $VER — statut $STATUS — commit $COMMIT — construit le $BUILT"
[ "$STATUS" = stable ] || printf '  [!!] version %s : NON qualifiée pour une installation commerciale (release candidate)\n' "$STATUS"

echo "6. Contenu de l'archive"
list=$(tar -tvzf "$ARCHIVE" 2>/dev/null) || fail 25 "archive illisible ou tronquée"
bad=$(printf '%s\n' "$list" | awk -v r="$ROOT" '
  { t = substr($1, 1, 1); n = $6; for (i = 7; i <= NF; i++) n = n " " $i }
  t != "-" && t != "d" { print "type " t " : " n; next }
  n ~ /^\// || n ~ /(^|\/)\.\.(\/|$)/ || index(n, r) != 1 { print "chemin : " n }' | head -n 5)
[ -z "$bad" ] || fail 25 "archive dangereuse (liens, chemins absolus ou hors de $ROOT) : $(printf '%s ' $bad)"
ok "$(printf '%s\n' "$list" | wc -l) entrées, fichiers et dossiers seulement, toutes sous $ROOT"

echo "7. Extraction"
[ ! -e "${ROOT%/}" ] || fail 26 "${ROOT%/} existe déjà ici : le supprimer ou travailler dans un dossier vide"
tar --no-same-owner -xzf "$ARCHIVE" || fail 25 "extraction impossible"
ok "extrait dans $(pwd)/${ROOT%/}"
cat <<EOF

VÉRIFICATION RÉUSSIE — DentalOS Server Setup $VER ($STATUS).
Suite :
  cd ${ROOT%/}
  sudo bin/dentalos-server-setup verify
  sudo bin/dentalos-server-setup self-install
  sudo dentalos-server-setup
EOF
