# Installation — télécharger, vérifier, lancer

Prérequis : Ubuntu Server **24.04 LTS** x86_64 installé manuellement (depuis l'ISO officielle Canonical), réseau avec accès HTTPS
sortant (github.com, archive.ubuntu.com, download.docker.com, pkgs.tailscale.com), un compte administrateur
membre de `sudo`. Outils utilisés, présents dans une installation serveur standard : `curl`, `tar`, `sha256sum`,
`ssh-keygen`, `sudo`. Pas de préparation hors ligne : le téléchargement et les étapes 02/03/04/12 exigent Internet.

## 1. Télécharger une version précise (compte ordinaire, sans sudo)

```sh
V=1.0.0-rc.8
B=https://github.com/talebdesign/dentalos-server-setup/releases/download/v$V
mkdir -p ~/dentalos-server-setup && cd ~/dentalos-server-setup
curl -fL --remote-name-all $B/dentalos-server-setup-$V.tar.gz $B/verify-release.sh $B/manifest.json $B/manifest.json.sig $B/CHANGELOG.md $B/SHA256SUMS $B/SHA256SUMS.sig
curl -fL -o allowed_signers https://raw.githubusercontent.com/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers
```

Une release contient : l'archive, `verify-release.sh`, `CHANGELOG.md`, `manifest.json` (produit, version, statut
`release-candidate` ou `stable`, commit, compatibilité, nom / taille / SHA-256 de chaque fichier), `SHA256SUMS`, et
les signatures `manifest.json.sig` et `SHA256SUMS.sig`. Téléchargement interrompu : relancer avec `-C -`.
Toujours une version **précise**, lue sur `https://github.com/talebdesign/dentalos-server-setup/releases`.

## 2. Vérifier l'authenticité (signature et clé)

```sh
ssh-keygen -Y verify -f allowed_signers -I releases@dentalos-server-setup -n dentalos-server-setup -s SHA256SUMS.sig < SHA256SUMS
```

Attendu : `Good "dentalos-server-setup" signature for releases@dentalos-server-setup with ED25519 key SHA256:…`.
L'empreinte `SHA256:…` affichée **à la fin de cette ligne** est celle de la clé qui a réellement signé : elle doit
être **identique**, caractère pour caractère, à l'empreinte officielle publiée par des canaux indépendants du
téléchargement (fiche de confiance du manuel technicien, version imprimée, et page sécurité de `dentaloslocal.com`).
Toute autre réponse, une empreinte différente ou l'absence d'empreinte de référence : **arrêter**, ne rien exécuter.
(Ne pas se fier à une empreinte calculée sur le fichier `allowed_signers` lui-même : seule compte celle de la clé
qui a signé.)

## 3. Vérifier l'intégrité, le manifeste et l'archive

```sh
sha256sum -c SHA256SUMS
bash verify-release.sh --fingerprint <empreinte officielle> --expect-version $V
```

`sha256sum` : quatre lignes `OK`. `verify-release.sh` (authentifié par les deux commandes précédentes) revérifie la
clé, les **deux** signatures, les empreintes, puis le manifeste signé (produit, version attendue — une version
ancienne présentée comme récente est refusée —, taille et empreinte de chaque fichier), refuse toute archive
contenant des liens, des chemins absolus ou des `..`, et extrait dans `./dentalos-server-setup-$V/`. Il s'exécute
sans root et sans réseau. Codes : 0 vérifié · 20 fichier manquant · 21 clé ou empreinte · 22 signature ·
23 empreinte SHA-256 · 24 manifeste · 25 archive dangereuse ou tronquée · 26 dossier déjà présent.

## 4. Lancer

```sh
cd dentalos-server-setup-$V
sudo bin/dentalos-server-setup verify          # intégrité de chaque fichier (MANIFEST.sha256) : « intégrité vérifiée »
sudo bin/dentalos-server-setup self-install    # /opt/dentalos-server-setup/<version> + commandes dans /usr/local/sbin
sudo dentalos-server-setup                     # menu
```

Parcours conseillé dans le menu : **1** (diagnostic, rien n'est modifié) → **c** (configuration) → **2** (simulation
puis préparation) → confirmations SSH et pare-feu après test d'une nouvelle connexion (**5**, **6**) → **3** (un
environnement par application) → **10** (rapport de conformité).

## 5. Consulter le rapport final

```sh
sudo dentalos-server-check                      # READY / READY WITH WARNINGS / NOT READY
sudo less /var/log/dentalos-server/reports/latest.txt
sudo cat  /var/log/dentalos-server/reports/latest.json   # pour DentalOS Dashboard
```

Codes de sortie : [automatisation.md](automatisation.md). Problèmes : [depannage.md](depannage.md).
