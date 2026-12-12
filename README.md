# DentalOS Server Setup

Outil de préparation des serveurs **Ubuntu Server 24.04 LTS** destinés à héberger DentalOS Local et d'autres
applications (Sanad, applications personnalisées), chacune dans un **environnement isolé** : compte Linux, Docker
rootless, ports, réseaux, sauvegardes et plafonds de ressources propres.

Server Setup **prépare** le serveur. Il n'installe aucune application métier : chaque application est ensuite
installée par son propre installateur, à partir des paramètres que Server Setup lui transmet.

*English: server preparation tool for Ubuntu Server 24.04 LTS (common system layer + isolated per-application
environments with rootless Docker). It never installs the business applications themselves. Documentation is in
French.*

## Démarrage rapide

Sur un Ubuntu Server 24.04 installé, connecté en console ou en SSH avec un compte administrateur :

```sh
V=1.0.0-rc.4
B=https://github.com/talebdesign/dentalos-server-setup/releases/download/v$V
mkdir -p ~/dentalos-server-setup && cd ~/dentalos-server-setup
curl -fL --remote-name-all $B/dentalos-server-setup-$V.tar.gz $B/verify-release.sh $B/manifest.json $B/manifest.json.sig $B/CHANGELOG.md $B/SHA256SUMS $B/SHA256SUMS.sig
curl -fL -o allowed_signers https://raw.githubusercontent.com/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers
```

Puis **vérifier l'authenticité et l'intégrité**, extraire et lancer : [docs/installation.md](docs/installation.md).
Ne jamais exécuter un script téléchargé sans cette vérification (aucune installation par `curl … | bash`).

```sh
sudo dentalos-server-setup            # menu interactif
```

```
DENTALOS SERVER SETUP V1
  1. Diagnostic initial du serveur (aucune modification)
  2. Préparation complète du système
  3. Ajouter un environnement applicatif
  4. Gérer les environnements existants
  5. Configurer SSH et sécurité
  6. Configurer le réseau et Tailscale
  7. Configurer le stockage et les sauvegardes
  8. Vérifier les services et la résilience
  9. Générer les fiches d'accès
 10. Générer le rapport de conformité
  0. Quitter
```

## Principes

- **Diagnostic d'abord, simulation possible** : le diagnostic ne modifie rien ; toute préparation peut être simulée.
- **Jamais destructif** : pas de réinitialisation du pare-feu, de Tailscale ou de SSH ; aucun compte, environnement
  Docker, sauvegarde ou partition supprimé ou modifié automatiquement ; aucun formatage sans confirmation tapée ;
  aucun redémarrage automatique.
- **Anti-verrouillage** : SSH et pare-feu validés avant application, retour arrière automatique après 10 minutes
  sans confirmation.
- **Multi-applications** : registre local, allocations sans chevauchement, environnements existants détectés et
  jamais repris.
- **Aucun secret** dans les fichiers, arguments de processus, journaux ou rapports.

## Documentation

| Document | Contenu |
|---|---|
| [docs/installation.md](docs/installation.md) | téléchargement, vérification, lancement |
| [docs/guide-technicien.md](docs/guide-technicien.md) | préparer un serveur pas à pas |
| [docs/environnements.md](docs/environnements.md) | créer un environnement applicatif (DentalOS Local, Sanad, personnalisé) |
| [docs/mise-a-jour.md](docs/mise-a-jour.md) | mettre à jour Server Setup sans toucher aux applications |
| [docs/depannage.md](docs/depannage.md) | symptômes et solutions |
| [docs/architecture.md](docs/architecture.md) | couches, code, principes de sûreté |
| [docs/configuration.md](docs/configuration.md) | schéma de configuration v1 |
| [docs/securite.md](docs/securite.md) · [docs/stockage.md](docs/stockage.md) · [docs/reseau-tailscale.md](docs/reseau-tailscale.md) | domaines |
| [docs/contrat-installateurs.md](docs/contrat-installateurs.md) | ce que reçoivent les installateurs d'applications |
| [docs/automatisation.md](docs/automatisation.md) | mode non interactif et codes de sortie |
| [docs/rapport-json.md](docs/rapport-json.md) | rapport `dentalos-server-check/1` |
| [docs/rapport-compatibilite.md](docs/rapport-compatibilite.md) | exigences matérielles |
| [docs/recette.md](docs/recette.md) | tests et résultats |
| [docs/publication.md](docs/publication.md) | publier et signer une version (mainteneurs) |
| [SECURITY.md](SECURITY.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [CHANGELOG.md](CHANGELOG.md) | |

## Licence et marques

Code sous licence **Apache 2.0** ([LICENSE](LICENSE)). « DentalOS Local » et « DentalOS » sont des marques : la
licence n'accorde aucun droit sur ces noms ([NOTICE](NOTICE)).
