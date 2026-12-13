# Publier une version (mainteneurs)

## Clé de signature (une seule fois, par le directeur)

Clé **dédiée** aux releases de Server Setup (Ed25519), indépendante des clés SSH personnelles, d'administration,
GitHub, de licences et des releases commerciales. Elle est générée **par le directeur, dans son propre terminal** ;
personne d'autre ne lit, ne copie ni ne manipule la clé privée ou sa phrase secrète.

Windows (PowerShell, OpenSSH intégré à Windows) :

```powershell
cd "$env:USERPROFILE\Documents\projects\dentalos server setup"
powershell -ExecutionPolicy Bypass -File tools\new-signing-key.ps1 -KeyPath "$env:USERPROFILE\dentalos-signing\dentalos-server-setup-release"
```

Git Bash (équivalent) : `bash tools/new-signing-key.sh ~/dentalos-signing/dentalos-server-setup-release`.

Le script refuse un chemin situé dans un dépôt et n'écrase jamais une clé existante ; `ssh-keygen` demande la phrase
secrète. Il affiche la ligne `allowed_signers` (clé **publique**) et l'empreinte `SHA256:…` : ce sont les deux seules
informations à transmettre.

### Conservation de la clé privée

La clé privée reste sur le poste du mainteneur, protégée par sa phrase secrète (format OpenSSH chiffré, dérivation
bcrypt) et lisible par son seul compte. Aucune sauvegarde n'est imposée : Server Setup est un outil public de
préparation de serveur, et la perte de la clé se traite par une rotation (ci-dessous), sans effet sur la
vérifiabilité des versions déjà publiées. Jamais de copie dans un dépôt Git, un nuage, une messagerie, GitHub, un
hébergement web, un conteneur ou une image.

### Publication de l'empreinte (trois canaux, qui doivent concorder)

1. dépôt : la ligne dans `keys/allowed_signers` ;
2. site `dentaloslocal.com/security` (FR / AR / EN) ;
3. fiche de confiance du manuel technicien (`docs/manuel/fiche-confiance.md`), imprimée et hors ligne.

## Construire, signer, publier

Tout se fait dans le **dépôt public candidat** produit par `tools/make-public-repo.sh` (historique neuf), jamais dans
le dépôt de développement : un `git push` depuis le dépôt de développement publierait son historique privé, et le
commit cité dans `manifest.json` doit exister dans l'historique public.

```sh
# 0. dans le dépôt de développement : VERSION, CHANGELOG.md, tests verts (bash tests/run.sh), commit, arbre propre
bash tools/make-public-repo.sh ../dentalos-server-setup-public          # dossier neuf, 1 commit, tag v<version>
cd ../dentalos-server-setup-public
# 1. artefacts et signature (le directeur, avec SA clé)
bash tools/make-release.sh                                              # dist/v<version>/
bash tools/sign-release.sh dist/v<version> ~/dentalos-signing/dentalos-server-setup-release
# 2. vérifier comme un technicien (installation.md §§ 2-4) sur une machine de laboratoire vierge
# 3. publication — UNIQUEMENT après le GO explicite du directeur
gh repo create talebdesign/dentalos-server-setup --public --source . --remote origin
git push origin main v<version>
gh release create v<version> --prerelease --title "DentalOS Server Setup <version>" --notes-file CHANGELOG.md    dist/v<version>/dentalos-server-setup-<version>.tar.gz dist/v<version>/verify-release.sh    dist/v<version>/manifest.json dist/v<version>/manifest.json.sig dist/v<version>/CHANGELOG.md    dist/v<version>/SHA256SUMS dist/v<version>/SHA256SUMS.sig
```

`--prerelease` tant que la version contient `-rc` ; une version **stable** n'est publiée qu'après la qualification
sur un serveur physique vierge.

## Format d'une release (`dentalos-server-setup-release/2`)

| Fichier | Rôle |
|---|---|
| `dentalos-server-setup-<v>.tar.gz` | un dossier racine, fichiers et dossiers seulement (ni lien ni fichier spécial), `MANIFEST.sha256` et `COMMIT` inclus ; reproductible (modes 644/755, propriétaire 0, date du commit, ordre trié) |
| `verify-release.sh` | vérificateur du technicien |
| `CHANGELOG.md` | notes de version |
| `manifest.json` | produit, version, statut (`release-candidate` / `stable`), `commercially_qualified`, commit, date, compatibilité (système, `handoff_version`, renvoi vers `docs/contrat-installateurs.md#compatibilite`), archive (racine, nombre de fichiers), liste `files` (nom, taille, SHA-256), schémas, paramètres de signature |
| `SHA256SUMS` | SHA-256 des quatre fichiers ci-dessus |
| `manifest.json.sig`, `SHA256SUMS.sig` | signatures OpenSSH (`ssh-keygen -Y sign -n dentalos-server-setup`) |

`allowed_signers` : `releases@dentalos-server-setup namespaces="dentalos-server-setup" ssh-ed25519 AAAA…`.
Vérification : `ssh-keygen -Y verify -f allowed_signers -I releases@dentalos-server-setup -n dentalos-server-setup
-s <fichier>.sig < <fichier>`.

## Rotation et révocation de la clé

| Situation | Procédure |
|---|---|
| Renouvellement planifié | générer la nouvelle clé (même procédure) ; publier sa ligne dans `allowed_signers` **à côté** de l'ancienne, annonce sur les trois canaux ; signer les versions suivantes avec la nouvelle ; retirer l'ancienne ligne au bout d'une période annoncée |
| Perte de la clé privée (sans compromission) | nouvelle clé (même procédure) ; sa ligne **remplace** l'ancienne dans `allowed_signers` ; nouvelle empreinte publiée sur les trois canaux, avec la date ; les versions déjà publiées restent vérifiables avec l'ancienne ligne, conservée dans l'historique du dépôt et sur la fiche datée |
| Compromission | retirer immédiatement l'ancienne ligne de `allowed_signers` ; publier la révocation (`SECURITY.md`, site, fiche) avec la date ; nouvelle clé ; **re-signer** les versions encore supportées (nouvelles signatures, mêmes archives) ; les signatures de l'ancienne clé ne doivent plus être acceptées |
| Vérifier une ancienne version | utiliser la ligne `allowed_signers` en vigueur à sa date (historique du dépôt, fiche datée), sauf clé révoquée pour compromission |

## Dépôt public

Le dépôt public est construit par `tools/make-public-repo.sh` à partir de la **liste explicite**
`publish/allowlist.txt` (rien d'autre n'est copié ; `internal/` ne l'est jamais), avec un historique neuf d'un seul
commit, l'identité publique du mainteneur et l'adresse no-reply de GitHub. Avant toute publication : audit du dossier
(secrets, clés, adresses privées, données, informations non publiques) — voir le rapport d'audit de confidentialité.
