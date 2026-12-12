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
| `<BACKUP_MOUNT>/<id>/` | sauvegardes d'**une** application | le compte, 700 |

Les données d'une application restent sous son compte (exigence de `deploy/lib/instance.sh` de DentalOS : tous les
dossiers sous `$HOME`). Les sauvegardes d'une application sont illisibles par une autre.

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
démarrage. Tant qu'il n'est pas monté, le point de montage vide est **immuable** (`chattr +i`) : aucune
application ne peut écrire par erreur sur le SSD interne à sa place.

## Contrôles (étape 11 et diagnostic)

Disque absent · présent mais non monté · monté en lecture seule · non inscriptible · plein (seuils
`DISK_WARN_PCT` / `DISK_CRIT_PCT`) · capacité insuffisante pour la rétention · dossier d'application absent ou
mal protégé · `/`, `/home`, `/var` pleins · budget disque de chaque compte (`DISK_BUDGET_GB`).

Dimensionnement : Σ(`BACKUP_DAILY_GB`) × `RETENTION_DAYS` × 1,2. Valeurs par défaut **estimées** (une sauvegarde
DentalOS de labo ≈ 70 Mo) : la mesure réelle avant livraison reste obligatoire. Référence : 1 To, 90 jours.

## Ce que Server Setup ne fait jamais

Formater sans confirmation tapée · supprimer, déplacer ou purger une sauvegarde · modifier le format de
sauvegarde d'une application (DentalOS : format v1/v2 chiffré, outils `instance-backup*.sh`) · appliquer une
rétention (c'est le rôle de l'application).
