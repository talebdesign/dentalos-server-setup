#!/bin/bash
# Creates the release signing key of DentalOS Server Setup — run ONCE by the maintainer, on his own workstation,
# ideally offline. ed25519, passphrase asked by ssh-keygen (never an argument). Prints the line for
# keys/allowed_signers and the fingerprint to publish through an INDEPENDENT channel (docs/publication.md).
#   bash tools/new-signing-key.sh ~/.ssh/dentalos-server-setup-release
set -euo pipefail
key=${1:?usage: new-signing-key.sh <path of the new private key, OUTSIDE the repository>}
case "$(realpath -m "$key")" in "$(realpath "$(dirname "$0")/..")"/*) echo "chemin DANS le dépôt : refusé" >&2; exit 1 ;; esac
[ ! -e "$key" ] || { echo "$key existe déjà : refusé (ne jamais écraser une clé)" >&2; exit 1; }
ssh-keygen -t ed25519 -C "DentalOS Server Setup releases" -f "$key"
chmod 600 "$key"
echo
echo "Ligne à placer dans keys/allowed_signers (clé PUBLIQUE, à valider dans le dépôt) :"
printf 'releases@dentalos-server-setup namespaces="dentalos-server-setup" %s\n' "$(cut -d' ' -f1,2 "$key.pub")"
echo
echo "Empreinte à publier par un canal indépendant (site, fiche technicien imprimée) :"
ssh-keygen -lf "$key.pub"
echo
echo "Sauvegarder la clé PRIVÉE $key hors ligne (2 supports), avec sa phrase de passe rangée séparément."
