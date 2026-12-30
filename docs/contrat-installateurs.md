# Contrat avec les installateurs d'applications

Server Setup prépare l'environnement ; l'installateur de chaque application (DentalOS Local, Sanad, autre)
installe l'application, sous le compte préparé, sans droits root.

## Ce que Server Setup garantit dans un environnement

| Élément | Garantie |
|---|---|
| Compte | nouveau compte dédié, mot de passe verrouillé, dossier 700, **aucun** sudo, hors des groupes `docker`/`sudo`/`adm`/`lxd`, clé SSH du technicien (obligatoire pour DentalOS Local) |
| Identité | UID/GID uniques ; plages subuid/subgid de 65 536 disjointes de toutes les autres |
| Docker | démon rootless propre (`/run/user/<uid>/docker.sock`), démarré au boot (linger), pool d'adresses `10.2xx.0.0/16` propre, journaux bornés ; DentalOS Local : magasin d'images containerd (`"features": { "containerd-snapshotter": true }`) ; Docker Compose ≥ 2.24.4 et buildx |
| Prérequis système | `rootlesskit` du paquet, profil AppArmor si nécessaire, `nf_tables`, `uidmap`, `git curl jq openssl perl sha256sum ss` |
| Réseau | bloc de 100 ports réservé, préfixe `10.x.y` libre pour les réseaux internes fixes, adresses de publication attendues au démarrage (attente bornée, jamais bloquante) |
| Ressources | `MemoryMax`, `CPUQuota`, `TasksMax` sur `user-<uid>.slice` |
| Sauvegardes | dossier 700 du compte sur le SSD externe (si configuré ; obligatoire pour DentalOS Local, sauf `BACKUP_EXEMPT=lab`) |
| Accès | règles UFW des ports exposés (UFW activé après la recette par défaut) ; commandes Tailscale Serve vers la **boucle locale** de l'application |

Server Setup ne lit ni n'écrit jamais les fichiers, `.env`, conteneurs, volumes ou sauvegardes de l'application, et
ne modifie pas un environnement pendant qu'un verrou d'installation, de mise à jour ou de migration de DentalOS
Local est tenu (`.install.lock`, `.migrate.lock`, `update/.lock`, `.backup.lock` de la sauvegarde quotidienne, dans
`~/dentalos/.install/`, ou dans le dossier d'état du profil `~/.config/dentalos/instance.env` : `DLI_DIR_STATE`, à
défaut `DLI_ROOT/.install`).

## Paramètres transmis : `~<compte>/.config/dentalos-server/handoff.env`

Fichier 644 appartenant au compte, sans secret, format `CLÉ=valeur` :

```
DSS_HANDOFF_VERSION=1
DSS_APP_ID=…            DSS_APP_KIND=dentalos-local|sanad|generic|witness      DSS_USER=…
DSS_PORT_BASE=…         DSS_PORT_END=…           DSS_SUBNET_PREFIX=10.x.y       DSS_DOCKER_POOL=10.2xx.0.0/16  (absent si keep)
DSS_BIND_ADDRESSES=…    DSS_TAILSCALE_SERVICE=svc:…   DSS_PUBLIC_URL=https://<service>.<tailnet>
DSS_BACKUP_DIR=<BACKUP_MOUNT>/<compte|id>   DSS_MEMORY_MAX=…         DSS_CPU_QUOTA=…
```

`DSS_BACKUP_DIR` est le dossier du SSD externe réservé à l'application : au nom de son **compte** pour DentalOS Local
(`/mnt/dentalos-backup/dentalos_local`, exigé tel quel par DentalOS Installer en instance client), au nom de son
identifiant pour les autres applications ; vide si aucun disque de sauvegarde n'est configuré. Pour DentalOS Local,
Server Setup rc.4 écrivait `<BACKUP_MOUNT>/<DSS_APP_ID>`, refusé par DentalOS Installer : l'étape 11 de la rc.5 réécrit
le fichier (jamais pendant une installation ou une mise à jour DentalOS en cours).

`DSS_DOCKER_POOL` est omis quand `DOCKER_POOL=keep` (aucun pool réservé) : le fichier compte alors 13 clés.

`sudo dentalos-server-setup app handoff <id>` affiche aussi les commandes de l'installateur avec ces valeurs.

## DentalOS Local

L'installateur lit directement ce fichier : `dentalos-install.sh init-profile --from-handoff` (lu, jamais exécuté ;
propriétaire, droits, version, type d'application et compte contrôlés ; une option contradictoire de la ligne de
commande est refusée ; tous les ports du profil doivent être dans le bloc réservé). Version minimale : voir
[Compatibilité](#compatibilite). Commandes affichées par `app handoff <id>`, avec le **kit signé** et le **paquet de
version** (ni clonage ni compilation chez le client), dans une session SSH **directe** du compte (ni `sudo -iu`, ni
`su` : bus systemd utilisateur requis) :

```sh
bash <kit>/deploy/installer/dentalos-install.sh init-profile --from-handoff --environment PROD   # + --lab 1 en laboratoire
bash <kit>/deploy/installer/dentalos-install.sh preflight
bash <kit>/deploy/installer/dentalos-install.sh install --mode new --release <dossier du paquet> --clinic-config <clinic.json>
# reprise d'un cabinet (mode B) :
bash <kit>/deploy/installer/dentalos-install.sh install --mode recovery --release <dossier du paquet> \
     --backup-manifest <fichier .manifest.json> --recovery-package <dossier> --admin-email <e-mail>
```

`--lab 1` est ajouté à la commande affichée quand l'environnement est exempté du disque de sauvegarde
(`BACKUP_EXEMPT=lab`). Le script de préparation administrateur de l'installateur n'est pas à relancer : son résultat
est celui que contrôle le `preflight`. Le service Tailscale de DentalOS Local est servi depuis sa boucle locale `PORT_BASE+53`
(commande affichée par l'installateur comme par Server Setup). En mode commercial, l'installateur exige le magasin
d'images containerd de Docker Engine : Server Setup l'active dans `~/.config/docker/daemon.json` du compte
(`"features": { "containerd-snapshotter": true }`) ; contrôle bloquant `<id>:image-store`. Ce fichier n'est écrit que
s'il n'existe pas (et jamais avec `DOCKER_POOL=keep`) : un `daemon.json` existant, y compris celui d'un environnement
préparé par une version antérieure, est conservé tel quel — le contrôle le signale alors.

## Sanad et applications personnalisées

L'installateur se connecte en SSH sous le compte, utilise `DOCKER_HOST=unix:///run/user/<uid>/docker.sock`,
publie ses ports dans `[DSS_PORT_BASE, DSS_PORT_END]` sur `127.0.0.1` ou sur `DSS_BIND_ADDRESSES` (jamais
`0.0.0.0`), place ses données sous le dossier du compte et ses sauvegardes dans `DSS_BACKUP_DIR`.

## Compatibilité

| Server Setup | `handoff.env` | DentalOS Installer |
|---|---|---|
| 1.0.0-rc.4 (publiée) | v1 | dossier de sauvegarde `<BACKUP_MOUNT>/<identifiant>`, **refusé** en instance client PROD |
| 1.0.0-rc.5 (non publiée) | v1 | dossier de sauvegarde `/mnt/dentalos-backup/<compte>` |
| 1.0.0-rc.6 | v1 | idem rc.5, plus les exigences ci-dessus (SSD, clé SSH, magasin containerd, `--release`) |
| 1.0.0-rc.7 | v1 | idem rc.6 (corrections P5.8 : serveur partagé, SSD absent bloquant) ; handoff inchangé |
| 1.0.0-rc.8 | v1 | code identique à la rc.7 (documentation seule) |
| **1.0.0** (finale) | v1 | code identique à la rc.8, qualifiée sur un serveur physique ; handoff inchangé |

Installateur minimal : une version qui lit un handoff (`init-profile --from-handoff`, DentalOS Local `d24a7d1` /
`268dab4` et suivantes), avec `--environment PROD` ; `--lab 1` pour un laboratoire. `handoff.env` v2 est reporté
(décision A6). Une installation chez un client exige la version **STABLE** consolidée de Server Setup (décision A11),
pas une release candidate. L'Installer ne lit pas la version de Server Setup : jusqu'à nouvel ordre, le technicien la
contrôle à la main avant `init-profile` (`dentalos-server-setup version`, comparée à
`delivery.compatibility.serverSetup` du paquet ; manuel du technicien, E.2). `manifest.json` de chaque release : `compatibility.handoff_version`.

Essais conjoints de la 1.0.0-rc.6 (laboratoire) : Installer `15e6537` et `93632e0` (`init-profile --from-handoff
--environment PROD`, `preflight`) acceptent le handoff des environnements neufs (base 57400), migrés depuis rc.4 et
repris par `storage adopt`. `DSS_TAILSCALE_SERVICE` **présent et vide** : « aucun service » pour l'Installer à partir de
`93632e0` ; les versions antérieures appliquent `svc:dentalos` en PROD.
