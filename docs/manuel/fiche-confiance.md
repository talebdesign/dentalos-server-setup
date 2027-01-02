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
| **Empreinte officielle de la clé publique** | **`SHA256:+E2n4CISCn6ykDE225hVYouU7kqIUV9w6Lf4tUSIloQ`** |
| Lecture par groupes de 4 | `+E2n 4CIS Cn6y kDE2 25hV YouU 7kqI UV9w 6Lf4 tUSI loQ` — 43 caractères après `SHA256:`, le premier est le signe **+**. Les trois « I » (positions 7, 28, 40) sont des **i majuscules** ; le seul « l » (position 41) est un **L minuscule** ; les deux « o » (positions 22, 42) sont des **o minuscules** ; les deux « S » (positions 8, 39) sont des **S majuscules**, le seul chiffre 5 est en position 18 ; aucun chiffre 0 ni 1 |
| Clé publique | `ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIANCgSEjnzRCnVfwoBRCQrVcCHh4pX7KntBd98meCOqY` |
| Clé générée le | 2026-12-30 — signe les versions à partir de la 1.0.0 ; aucune révocation |
| Clé précédente | `SHA256:l15z2yB28clE8//+XiqwFzCmyM6vTlkil3RWpA6dP6M` (clé du 2026-12-12), **retirée** le 2026-12-30 sans compromission (phrase secrète perdue). **Seule version publiée signée avec cette clé : 1.0.0-rc.4** ; toute version à partir de la 1.0.0 signée avec elle est à refuser |
| Date de cette fiche | 2026-12-31 — même empreinte que la fiche du 2026-12-30 (précision sur la clé précédente) ; remplace la fiche du 2026-12-12 ; valable jusqu'à la publication d'une fiche plus récente |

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
