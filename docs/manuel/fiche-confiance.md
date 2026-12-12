# Fiche de confiance — vérification des versions de DentalOS Server Setup

| | |
|---|---|
| Éditeur | Abdelilah Taleb |
| Produit | DentalOS Server Setup |
| Dépôt officiel | `https://github.com/talebdesign/dentalos-server-setup` |
| Algorithme | Ed25519 — signature OpenSSH (`ssh-keygen -Y`) |
| Identité du signataire | `releases@dentalos-server-setup` |
| Namespace | `dentalos-server-setup` |
| Fichiers signés | `manifest.json` (→ `manifest.json.sig`) et `SHA256SUMS` (→ `SHA256SUMS.sig`) |
| **Empreinte officielle de la clé publique** | **`SHA256:l15z2yB28clE8//+XiqwFzCmyM6vTlkil3RWpA6dP6M`** |
| Lecture par groupes de 4 | `l15z 2yB2 8clE 8//+ Xiqw FzCm yM6v Tlki l3RW pA6d P6M` — 43 caractères après `SHA256:`. Les quatre « l » (positions 1, 11, 30, 33) sont des **L minuscules** ; le seul **chiffre 1** est le 2ᵉ caractère ; aucun O ni 0 |
| Clé publique | `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP0Wb4+7QhWgLCG6lsExS/gst6hIY3P7NuQSRlrwn9M5` |
| Clé générée le | 2026-12-12 — aucune rotation, aucune révocation |
| Date de cette fiche | 2026-12-12 — valable jusqu'à la publication d'une fiche plus récente |

L'empreinte figure sur trois canaux qui doivent **concorder** : cette fiche (manuel, imprimé ou hors ligne), la page
sécurité du site `dentaloslocal.com`, le fichier `keys/allowed_signers` du dépôt officiel.

## Vérifier (compte ordinaire, dans le dossier téléchargé)

```sh
ssh-keygen -Y verify -f allowed_signers -I releases@dentalos-server-setup -n dentalos-server-setup -s SHA256SUMS.sig < SHA256SUMS
# → « Good … with ED25519 key SHA256:… » : l'empreinte de CETTE ligne = empreinte officielle ?
sha256sum -c SHA256SUMS
bash verify-release.sh --fingerprint <empreinte officielle> --expect-version <version>
```

## En cas de divergence

- Empreinte différente, signature refusée, ligne `FAILED`, ou `ÉCHEC DE LA VÉRIFICATION` : **ne rien exécuter**,
  supprimer le dossier, ne pas réessayer avec un autre fichier trouvé ailleurs.
- Prévenir l'éditeur par le signalement privé du dépôt (onglet *Security*) en précisant la version, la date, la
  commande et le message obtenu.
- Une clé révoquée ou remplacée est annoncée sur les trois canaux ; une version signée par une clé révoquée ne doit
  plus être installée.
