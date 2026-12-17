# Stockage

## Organisation standard

| Emplacement | Contenu | Propriétaire, mode |
|---|---|---|
| `/etc/dentalos-server/` | `server.conf`, `apps.d/`, `registry/` (aucun secret) | root, 755 / 644 |
| `/var/lib/dentalos-server/` | état de reprise, inventaire des versions, copies des fichiers réécrits, autotests | root, 700 |
| `/var/log/dentalos-server/` | `setup.log`, `reports/` (diagnostics txt/json, fiches d'accès) | root, 700 / 600 |
| `/opt/dentalos-server-setup/<version>/`, `current` | l'outil installé | root, 755 |
| `/home/<compte>/` | **tout** ce qui appartient à une application | le compte, 700 |
| `/home/<compte>/.local/share/docker/` | images, conteneurs, volumes de son démon rootless | le compte |
| `/home/<compte>/dentalos/…` (DentalOS) | `supabase`, `app`, `labs`, `backups` (locales), `models` (IA Cephalus), `recovery` (paquets PRA), `.install` (état, instantanés de mise à jour), certificats et secrets dans les `.env` 600 et les volumes | le compte, disposés par **son installateur** |
| `<BACKUP_MOUNT>/` (`/mnt/dentalos-backup`) | SSD externe, `.dentalos-backup-volume` (repère) | root, 755 |
| `<BACKUP_MOUNT>/<compte>/` (DentalOS Local) ou `<BACKUP_MOUNT>/<id>/` (autres applications) | sauvegardes d'**une** application (`/mnt/dentalos-backup/dentalos_local`, `/mnt/dentalos-backup/sanad`) | le compte, 700 |

Les données d'une application restent sous son compte (exigence de `deploy/lib/instance.sh` de DentalOS : tous les
dossiers sous `$HOME`). Les sauvegardes d'une application sont illisibles par une autre.

Pour DentalOS Local, le dossier de sauvegarde porte le nom du **compte**, pas l'identifiant de l'environnement :
DentalOS Installer (standard STD-09 de DentalOS Local) n'accepte, pour une instance client, que
`/mnt/dentalos-backup/<compte>`. Il ne faut donc pas changer `BACKUP_MOUNT` sur un serveur DentalOS Local : la
préparation d'un environnement DentalOS Local est refusée (contrôle bloquant `<id>:backup-std`). Les autres applications gardent un dossier au nom de leur identifiant (inchangé depuis la rc.4).
Depuis la 1.0.0-rc.5, l'étape 11 corrige le registre et `handoff.env` d'un environnement DentalOS Local préparé par une
version antérieure (`<BACKUP_MOUNT>/<identifiant>`) ; l'ancien dossier est **conservé tel quel** (contrôle
`<id>:backup-legacy`) : ses sauvegardes se reprennent par la procédure de l'application ; vide et sans usage, il peut
être retiré par `sudo rmdir` (qui refuse un dossier non vide), ce qui fait disparaître l'avertissement. Un dossier
existant qui appartient à un autre compte (ou à root et non vide) n'est jamais repris : pour DentalOS Local, la
préparation s'arrête après la création du compte, réservations conservées (l'installateur se rabattrait sinon sur ce
même dossier) : `storage adopt <id>` si c'est le dossier d'un serveur précédent, puis relancer la préparation ; hors
préparation (étape 11 seule), le chemin transmis est conservé (jamais vide ; l'installateur n'y écrit rien) et
`<id>:backup-dir` est bloquant ; pour les autres applications,
avertissement et `DSS_BACKUP_DIR` vide.

**SSD obligatoire pour DentalOS Local** : sans `EXTERNAL_DISK_UUID`, la préparation d'un environnement DentalOS Local
est refusée avant toute réservation ; le SSD doit donc être branché et configuré (étape 11) **avant**. Laboratoire sans
disque seulement : `BACKUP_EXEMPT=lab` (journalisé ; contrôle `<id>:backup-exempt` ; interdit chez un client).

## Reprise du dossier d'un serveur précédent (reprise après sinistre)

Nouveau serveur, SSD de l'ancien rebranché : le dossier `/mnt/dentalos-backup/<compte>` appartient à un UID qui n'a
aucun compte ici. `sudo dentalos-server-setup storage adopt <id>` (menu **7 → 6**) : interactif seulement (refusé en
mode non interactif), disque monté, aucune opération DentalOS en cours ; affiche le dossier, le nombre de fichiers, la
taille et le plus récent, puis demande de **taper le nom du compte**. Il attribue le dossier et son contenu au compte
de `<id>` (`chown -R`), dossier en 700, fichiers inchangés ; rien n'est déplacé ni supprimé. Jamais pour un dossier
appartenant à root ou à un compte existant, ni s'il contient une entrée d'un autre propriétaire, un lien physique ou un
point de montage (liste affichée, à examiner). Ensuite : relancer la préparation de l'environnement (`app add`), qui reprend le dossier
et écrit `handoff.env`.

## Partitionnement conseillé (SSD 512 Go, LVM)

Toutes les données applicatives sont sous `/home/<compte>` : c'est ce système de fichiers (plus l'espace libre de son
groupe LVM) que mesure l'étape 01. Exemple validé en recette : ESP 1 Gio, `/boot` 2 Gio, `/` 60 Gio,
`/var/log` 10 Gio, `/home` ≈ 240 Gio, reste **libre** dans le groupe de volumes pour `lvextend -r` à chaud.

## SSD externe

1. `sudo dentalos-server-setup storage disks` : repérer le disque (modèle, numéro de série, taille, `TRAN=usb`).
2. Disque neuf seulement : `sudo dentalos-server-setup storage format /dev/disk/by-id/usb-…` — interactif, refusé
   en mode non interactif, refusé sur le disque système ou une partition montée ; double confirmation tapée
   (numéro de série, puis `FORMATER`). GPT + une partition ext4 `DENTALOS-BKP`.
3. Reporter l'UUID affiché dans `EXTERNAL_DISK_UUID`, puis `sudo dentalos-server-setup step 11`.

L'étape 11 ajoute à `/etc/fstab` (copie préalable) : `UUID=… /mnt/dentalos-backup ext4
defaults,nofail,noatime,x-systemd.device-timeout=10s 0 2`. `nofail` : un disque absent ne bloque jamais le
démarrage. Si `/etc/fstab` déclare déjà cet UUID sur un **autre** point de montage que `BACKUP_MOUNT`, l'étape
s'arrête sans rien modifier (à corriger ensemble avec l'éditeur : ligne de `/etc/fstab` et `BACKUP_MOUNT`). Tant
qu'il n'est pas monté, le point de montage vide est **immuable** (`chattr +i`) : aucune
application ne peut écrire par erreur sur le SSD interne à sa place.

## SSD débranché puis rebranché

Le serveur démarre sans le SSD (`nofail`) et rien n'est écrit sur le SSD interne à sa place. Un SSD rebranché **à
chaud** n'est pas remonté automatiquement : `sudo mount -a`, puis `sudo dentalos-server-check` (`backup-disk` OK).
Au redémarrage suivant, il est monté normalement.

## Contrôles (étape 11 et diagnostic)

Disque non configuré, absent, présent mais non monté, en lecture seule ou non inscriptible : **bloquant** (NOT READY) s'il
existe un environnement DentalOS Local non exempté (rc.7), sinon signalé ·  ligne `/etc/fstab` vers un autre point de montage (`backup-fstab`, FAIL) · plein (seuils
`DISK_WARN_PCT` / `DISK_CRIT_PCT`) · capacité insuffisante pour la rétention · dossier d'application absent ou
mal protégé · ancien dossier rc.4 présent · registre ou `handoff.env` non aligné · `BACKUP_MOUNT` non standard pour
DentalOS Local (bloquant) · exemption de laboratoire · `/`, `/home`, `/var` pleins · budget disque de chaque compte (`DISK_BUDGET_GB`).

Dimensionnement : Σ(`BACKUP_DAILY_GB`) × `RETENTION_DAYS` × 1,2. Valeurs par défaut **estimées** (une sauvegarde
DentalOS de labo ≈ 70 Mo) : la mesure réelle avant livraison reste obligatoire. Référence : 1 To, 90 jours.

## Ce que Server Setup ne fait jamais

Formater sans confirmation tapée · supprimer, déplacer ou purger une sauvegarde · modifier le format de
sauvegarde d'une application (DentalOS : format v1/v2 chiffré, outils `instance-backup*.sh`) · appliquer une
rétention (c'est le rôle de l'application).
