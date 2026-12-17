# Manuel du technicien — DentalOS Server Setup

Version du manuel : 1.0.0-rc.7 (corrective après la qualification P5.8, **non qualifiée pour une installation commerciale**) · 2026-12-17
Éditeur : Abdelilah Taleb · Produit : DentalOS Server Setup · Licence du logiciel : Apache 2.0

Ce manuel permet de préparer un serveur sans autre assistance. Il concerne **uniquement** DentalOS Server Setup :
l'installation de DentalOS Local, de Sanad ou d'une autre application relève du manuel de cette application.

> Conventions : `$` = commande à taper en compte administrateur (sudo) ; les valeurs entre `<…>` sont à remplacer.
> Une commande qui modifie le serveur peut toujours être **simulée** d'abord avec `--dry-run`.

---

## Partie A — Préparation

### A.1 Matériel

| Élément | Minimum (sinon refus, rien n'est modifié) | Recommandé (référence commerciale) |
|---|---|---|
| Processeur | x86-64 avec SSE4.2/POPCNT (x86-64-v2), 2 cœurs | Intel Core i5 ou équivalent, 4 cœurs, AVX2 |
| Mémoire visible | 3,5 Gio (machine « 4 Go ») | 16 Go (une instance DentalOS Local est plafonnée à 6 Go) |
| Disque système | 5 Gio libres sur `/` ; 40 Gio pour les données (`/home` + réserve LVM) | SSD 512 Go ; ≥ 100 Gio de données |
| Sauvegarde | — | SSD externe USB 1 To |
| Réseau | une interface | Ethernet Gigabit, réservation DHCP |
| Alimentation | — | onduleur (autonomie ≥ 10 min) |

Le contrôle « 1. Diagnostic » du menu indique exactement ce qui manque ou ce qui est en dessous de la référence.

### A.2 BIOS / UEFI

- « Restore on AC Power Loss » = **Power On** (le serveur redémarre seul après une coupure).
- Démarrage UEFI, SSD interne en premier ; démarrage USB désactivé après l'installation.
- Virtualisation (VT-x) activée ; mot de passe administrateur du BIOS défini et remis au propriétaire.

### A.3 Onduleur

Brancher le serveur **et** la box sur l'onduleur ; mesurer l'autonomie. Une coupure réelle n'est testée qu'en
fenêtre autorisée par le propriétaire.

### A.4 Ubuntu Server 24.04 LTS

Installer Ubuntu Server **24.04 LTS** manuellement depuis l'ISO officielle Canonical : architecture amd64, OpenSSH
installé, un compte administrateur personnel (membre de `sudo`), partitionnement conseillé avec LVM :

| Volume | Taille (SSD 512 Go) |
|---|---|
| EFI | 1 Gio |
| `/boot` | 2 Gio |
| `/` | 60 Gio |
| `/var/log` | 10 Gio (facultatif) |
| `/home` | ≈ 240 Gio — **toutes les données des applications sont ici** |
| libre dans le groupe LVM | le reste (≈ 165 Gio), pour agrandir `/home` à chaud plus tard |

### A.5 Réseau et réservation DHCP

Brancher en Ethernet ; dans la box du cabinet, **réserver** l'adresse IP du serveur (adresse MAC → IP fixe). Noter
le réseau du cabinet (ex. `192.168.1.0/24`) et l'adresse du serveur. Le serveur doit joindre en HTTPS
github.com, archive.ubuntu.com, download.docker.com et pkgs.tailscale.com (pas de préparation hors ligne). Site qui
impose un proxy : `HTTPS_PROXY=http://<hôte>:<port>` dans la configuration (sans identifiants ; direct par défaut).

### A.6 Accès SSH du technicien

Sur votre poste (Windows : PowerShell), une clé **personnelle**, jamais partagée entre clients :

```powershell
ssh-keygen -t ed25519 -C "<prénom>-<cabinet>"
type $env:USERPROFILE\.ssh\id_ed25519.pub        # clé PUBLIQUE à coller dans l'assistant
ssh <compte>@<adresse du serveur>
```

### A.7 SSD externe de sauvegarde

Étiqueter le disque (numéro de série noté). Disque neuf : il sera formaté depuis le menu **7** (confirmation par
numéro de série). Disque déjà formaté en ext4 : il suffit de noter son UUID (menu **7 → 2**). Pour DentalOS Local
chez un client, le SSD est **obligatoire** et doit être configuré **avant** de créer l'environnement (sinon refus).

---

## Partie B — Téléchargement sécurisé

### B.1 Dépôt officiel et version

Dépôt officiel : `https://github.com/talebdesign/dentalos-server-setup` — rubrique *Releases*. Choisir une version
**précise** ; une version « rc » (release candidate) n'est pas qualifiée pour une installation commerciale.

### B.2 Télécharger (compte ordinaire, sans sudo)

```sh
V=<version, ex. 1.0.0-rc.7>
B=https://github.com/talebdesign/dentalos-server-setup/releases/download/v$V
mkdir -p ~/dentalos-server-setup && cd ~/dentalos-server-setup
curl -fL --remote-name-all $B/dentalos-server-setup-$V.tar.gz $B/verify-release.sh $B/manifest.json $B/manifest.json.sig $B/CHANGELOG.md $B/SHA256SUMS $B/SHA256SUMS.sig
curl -fL -o allowed_signers https://raw.githubusercontent.com/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers
```

Téléchargement interrompu : relancer la même ligne avec `-C -` pour reprendre. Erreur 404 : version inexistante.

### B.3 Vérifier l'empreinte de la clé publique

L'**empreinte officielle** (`SHA256:…`) s'obtient par un canal **indépendant** du téléchargement : la fiche de
confiance de ce manuel (version imprimée) **et** la page sécurité du site `dentaloslocal.com`. Les deux doivent
concorder. On la compare à l'empreinte de la clé qui a **réellement signé**, affichée par la vérification ci-dessous
(B.4) ; ne jamais se fier à une empreinte calculée sur le fichier `allowed_signers` lui-même.

### B.4 Vérifier signature, empreintes, contenu, puis extraire

Méthode manuelle (première confiance, sans exécuter aucun fichier téléchargé) :

```sh
ssh-keygen -Y verify -f allowed_signers -I releases@dentalos-server-setup -n dentalos-server-setup -s SHA256SUMS.sig < SHA256SUMS
sha256sum -c SHA256SUMS
```

Attendu : `Good "dentalos-server-setup" signature for releases@dentalos-server-setup with ED25519 key SHA256:…` —
l'empreinte en fin de ligne doit être **identique** à l'empreinte officielle, sinon **arrêter** — puis 4 lignes `OK`.
Ensuite le vérificateur (désormais authentifié) contrôle le manifeste signé, la version, l'absence de liens ou de
chemins dangereux dans l'archive, et l'extrait :

```sh
bash verify-release.sh --fingerprint <empreinte officielle> --expect-version $V
```

Attendu : sept lignes `[OK]` puis `VÉRIFICATION RÉUSSIE`. Toute autre issue s'arrête avec `ÉCHEC DE LA
VÉRIFICATION` et un code : 20 fichier manquant · 21 clé/empreinte · 22 signature · 23 empreinte SHA-256 ·
24 manifeste (dont version ancienne) · 25 archive dangereuse ou tronquée · 26 dossier déjà présent.
**Ne jamais contourner un échec.**

### B.5 Lancer

```sh
cd dentalos-server-setup-$V
sudo bin/dentalos-server-setup verify          # « intégrité vérifiée : N fichiers »
sudo bin/dentalos-server-setup self-install    # installe /opt/dentalos-server-setup/<version> et les commandes
sudo dentalos-server-setup                     # menu
```

---

## Partie C — Le menu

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
  c. Modifier la configuration du serveur     l. Liste de contrôle manuelle (BIOS, onduleur)
  0. Quitter
```

Règles communes : une question laissée vide prend la valeur proposée entre crochets ; `q` annule ; une erreur ou un
refus ramène au menu (rien n'est laissé à moitié : l'étape sera reprise) ; toute modification est résumée et
confirmée ; `Entrée` revient au menu. Le menu fonctionne en console comme en SSH.

| Entrée | Objectif | Prérequis | Résultat attendu | Erreurs possibles |
|---|---|---|---|---|
| **1** Diagnostic | état complet, sans rien modifier | aucun | tableau OK/WARN/FAIL et verdict READY / READY WITH WARNINGS / NOT READY | aucune (lecture seule) |
| **c** Configuration | écrire `/etc/dentalos-server/server.conf` | aucun | assistant : administrateur (le compte qui a lancé sudo), clé publique (fichier ou collée), fuseau, réseau, adresse, UFW, Tailscale, SSD (UUID), rétention ; résumé ; enregistrement validé | clé privée collée → refus ; valeur interdite → refus ; `q` → rien n'est écrit |
| **2** Préparation | les 13 étapes | configuration (sinon l'assistant s'ouvre) | simulation détaillée sur demande, confirmation, exécution, verdict ; reprise proposée si une préparation précédente est incomplète | étape 01 bloquante → arrêt sans modification ; étape en échec → message + reprise au prochain passage |
| **3** Environnement | un environnement par application | préparation faite ; DentalOS Local : SSD configuré, clé SSH | profil DentalOS Local / Sanad / personnalisé, valeurs modifiables, simulation, confirmation | compte existant hors registre → refus ; bloc de ports occupé → refus ; DentalOS Local sans SSD ou sans clé → refus |
| **4** Gérer | vérifier, conflits, paramètres pour l'installateur, plan de désinstallation | environnements | rapports | — |
| **5** SSH | durcir, confirmer, annuler, lister/révoquer les clés, comptes | clé personnelle valide | SSH par clés uniquement, root refusé, retour arrière automatique 10 min sans confirmation | pas de clé → mots de passe conservés (pas de verrouillage) |
| **6** Réseau | plan du pare-feu, préparation des règles (étape 09), **8** activation après la recette, confirmation, Tailscale, commandes Serve, diagnostic réseau | configuration | règles ajoutées (jamais de réinitialisation) ; activation : désactivation automatique 10 min sans confirmation | accès SSH non prouvé → pare-feu NON activé |
| **7** Stockage | disques et LVM (lecture), disques candidats, application, formatage d'un SSD, procédure LVM, **6** reprise du dossier d'un serveur précédent | SSD branché | montage par UUID, dossiers de sauvegarde par application | formatage : double confirmation tapée (numéro de série, puis `FORMATER`) ; reprise : nom du compte tapé ; `/etc/fstab` vers un autre point de montage → arrêt sans modification |
| **8** Services | ordre de démarrage, moteurs Docker, unités en échec | préparation | état ; réapplication de l'étape 07 sur demande | — |
| **9** Fiches d'accès | fiche client par environnement | environnement | Markdown + HTML imprimable dans `/var/log/dentalos-server/reports/` | identifiant inconnu |
| **10** Conformité | rapport final | aucun | `latest.txt` (technicien) et `latest.json` (DentalOS Dashboard) | — |

Sans terminal interactif (script), le menu n'est pas affiché : utiliser les commandes de la partie D.

---

## Partie D — Préparation du serveur (13 étapes)

`$ sudo dentalos-server-setup --dry-run init` simule ; `$ sudo dentalos-server-setup init` applique ;
`$ sudo dentalos-server-setup resume` reprend ; `$ sudo dentalos-server-setup step <NN>` rejoue une étape ;
`$ sudo dentalos-server-setup status` affiche l'état. Les étapes sont idempotentes : les relancer ne duplique rien.

> `init` = serveur neuf ou dédié. Sur un serveur partagé existant, **jamais `init`** (il changerait pour tout l'hôte
> SSH, journald, fail2ban et un fuseau encore en `UTC`) : seulement `app add` / menu **3**.

| Étape | Ce qu'elle fait | Ce qu'elle ne fait jamais |
|---|---|---|
| 01 Matériel | contrôle (processeur, mémoire, disques, LVM, réseau, DNS, Internet, existant) ; liste de contrôle manuelle : `$ sudo dentalos-server-setup checklist` | modifier quoi que ce soit ; un prérequis bloquant arrête tout **avant** toute modification |
| 02 Mises à jour | correctifs (complets sur serveur dédié, sécurité seule sur serveur partagé), mises à jour de sécurité automatiques | redémarrer ; changer de version d'Ubuntu ; redémarrer un service d'une autre application |
| 03 Dépendances | outils depuis les dépôts Ubuntu, inventaire des versions | exécuter un script distant |
| 04 Docker rootless | dépôt officiel Docker (empreinte de clé vérifiée), prérequis noyau/AppArmor | arrêter, reconfigurer ou mettre à niveau un Docker système existant ; retirer `docker.io` (refus) |
| 05 Compose | Docker Compose ≥ 2.24.4, autotest réel par application | modifier les fichiers des applications |
| 06 Comptes | administrateur, techniciens, environnements listés dans `APPS` | reprendre un compte existant ; donner sudo à un compte applicatif |
| 07 Systemd | ordre de démarrage borné par application, journal persistant | attendre Internet ou Tailscale au démarrage |
| 08 SSH | clés seulement (si clé valide), root refusé, fail2ban, révocation | verrouiller : retour arrière automatique si non confirmé |
| 09 Pare-feu | UFW : règles ajoutées, règles Server Setup obsolètes retirées ; par défaut règles **préparées**, UFW activé plus tard (`firewall enable`, après la recette) | réinitialiser ; activer sans accès SSH prouvé ; activer sur serveur partagé sans accord |
| 10 Heure | fuseau, NTP, horloge matérielle en UTC | changer le fuseau d'un serveur partagé déjà réglé |
| 11 Stockage | SSD externe par UUID (`nofail`), point de montage protégé, un dossier par application (DentalOS Local : au nom de son compte, `/mnt/dentalos-backup/<compte>`) | formater ; supprimer une sauvegarde ; modifier une ligne `/etc/fstab` existante (point de montage différent → arrêt) |
| 12 Tailscale | installation officielle, enrôlement par clé à usage unique | `tailscale serve reset` ; modifier un service existant |
| 13 Diagnostic | rapport final | — |

Confirmations : **garder la session ouverte**, ouvrir une **nouvelle** connexion depuis votre poste
(`ssh <compte>@<adresse>` doit réussir ; `ssh -o PubkeyAuthentication=no <compte>@<adresse>` doit être refusé), puis
`$ sudo dentalos-server-setup ssh confirm` (menu 5). Pare-feu (`FIREWALL_ACTIVATION=after-acceptance`, défaut) : après
la recette des applications, `$ sudo dentalos-server-setup firewall enable` (menu **6 → 8**), nouvelle connexion et
accès aux applications testés, puis `$ sudo dentalos-server-setup firewall confirm` (menu 6 → 3). Avec `during-setup`,
UFW est activé par l'étape 09 et se confirme de même.

---

## Partie E — Gestion des applications

| Action | Commande (ou menu) |
|---|---|
| Environnement DentalOS Local | menu **3** → 1 (compte `dentalos_local`, 6 Go, 250 %, bloc `57400` si libre, ports +54/+64 au LAN, `svc:dentalos`) ; SSD configuré et clé SSH obligatoires (laboratoire sans SSD : `BACKUP_EXEMPT=lab` dans `apps.d/<id>.conf`) |
| Environnement Sanad | menu **3** → 2 (compte `sanad_app`, 2 Go, 100 %, `svc:sanad`) |
| Environnement personnalisé | menu **3** → 3, ou `$ sudo dentalos-server-setup app add --id <id> APP_KIND=generic APP_USER=<compte> MEMORY_MAX=2G CPU_QUOTA=100%` |
| Paramètres pour l'installateur | `$ sudo dentalos-server-setup app handoff <id>` (et `~<compte>/.config/dentalos-server/handoff.env`) |
| Vérifier | `$ sudo dentalos-server-setup app verify <id> --selftest` |
| Modifier les plafonds | éditer `MEMORY_MAX` / `CPU_QUOTA` dans `/etc/dentalos-server/apps.d/<id>.conf`, puis `$ sudo dentalos-server-setup app add /etc/dentalos-server/apps.d/<id>.conf` (réservations conservées, plafonds appliqués) |
| Conflits | `$ sudo dentalos-server-setup app conflicts` |
| Liste | `$ sudo dentalos-server-setup app list` |
| Plan de désinstallation | `$ sudo dentalos-server-setup app uninstall-plan <id>` |

> Les profils (6 Go / 250 % pour DentalOS Local, 2 Go / 100 % pour Sanad) sont des **valeurs initiales**, pas des
> plafonds qualifiés : la qualification avec DentalOS Local complet (PostgreSQL, Supabase, Cephalus, Realtime,
> LabsPortal, sauvegardes, Updater) reste à faire. Le diagnostic signale si la somme des plafonds dépasse la mémoire.
>
> Un **plan de désinstallation n'est pas une autorisation** : il est seulement affiché ; l'exécuter est une
> décision du propriétaire, ligne par ligne. Les sauvegardes ne font jamais partie du plan.

L'application elle-même s'installe ensuite **par son installateur**, dans une session SSH **directe** du compte de
l'environnement (ni `su`, ni `sudo -iu`). DentalOS Local : kit signé et paquet de version, `init-profile
--from-handoff --environment PROD`, `preflight`, `install --mode new --release … --clinic-config …` (mode B :
`--mode recovery`) — commandes exactes : `app handoff <id>`.

---

## Partie F — Livraison des accès

| Accès | Pour qui | Comment |
|---|---|---|
| Administrateur | technicien / propriétaire | SSH par clé personnelle ; console + mot de passe de l'administrateur en secours |
| Client — réseau local | cabinet | `https://<adresse LAN>:<port>` (fiche d'accès) ; certificat local de l'application |
| Client — à distance | cabinet | Tailscale : application installée depuis `https://tailscale.com/download`, appareil **invité** et **approuvé** par l'administrateur du tailnet du cabinet, adresse `https://<service>.<tailnet>.ts.net` |

Approbation d'un service : dans la console Tailscale du cabinet, définir et approuver `svc:<nom>`, puis sur le
serveur la commande affichée par `$ sudo dentalos-server-setup access-sheet <id>` (boucle locale, jamais
`serve reset`). Fiche client : menu **9** (Markdown + HTML imprimable, aucun secret). Révoquer un accès : retirer
l'appareil ou l'utilisateur dans la console Tailscale, désactiver le compte dans l'application ; clé SSH d'un
technicien : `$ sudo dentalos-server-setup ssh revoke <clé.pub | SHA256:…>`.

---

## Partie G — Maintenance et dépannage

| Problème | Que faire |
|---|---|
| SSH inaccessible après durcissement | attendre 10 min (retour arrière automatique) ; sinon console : `$ sudo dentalos-server-setup ssh rollback` |
| Pare-feu bloque | 10 min ; console : `$ sudo dentalos-server-setup firewall rollback` ; plan : `firewall plan` |
| « UFW préparé, non activé » | normal avant la recette : `$ sudo dentalos-server-setup firewall enable` ensuite |
| SSD obligatoire / `BACKUP_MOUNT` refusé (DentalOS Local) | configurer le SSD (menu **7**), `BACKUP_MOUNT=/mnt/dentalos-backup` |
| Dossier de sauvegarde d'un serveur précédent | `$ sudo dentalos-server-setup storage adopt <id>` (menu **7 → 6**), puis `step 11` |
| Docker « injoignable » pour une application | `$ sudo dentalos-server-setup app verify <id>` ; `$ sudo loginctl enable-linger <compte>` |
| « paquet docker.io installé » | Docker d'Ubuntu présent : à traiter avec les responsables des applications qui l'utilisent ; rien n'a été modifié |
| Réseau / DNS / Internet | menu **6 → 7** (route, DNS, accès aux dépôts) |
| Tailscale non enrôlé | clé à usage unique de l'administrateur du tailnet ; menu **6 → 5** |
| SSD externe absent | diagnostic NOT READY (DentalOS Local) ; le serveur démarre quand même ; rebrancher, `sudo mount -a`, nouveau diagnostic ; rien n'est écrit sur le SSD interne à sa place |
| Disque plein / ressources insuffisantes | menu **7 → 1** ; procédure d'agrandissement LVM : menu **7 → 5** (jamais automatique) |
| Après un redémarrage | menu **8** ; `$ sudo dentalos-server-check` |
| Une étape échoue | lire le message, corriger, menu **2** (reprise proposée) ou `$ sudo dentalos-server-setup resume` |

Accès de secours : console locale (compte administrateur et mot de passe de console) ; retours arrière automatiques
de 10 min (SSH, pare-feu) ; SSH par Tailscale (`tailscale0`) si le LAN est coupé.

Journal : `/var/log/dentalos-server/setup.log`. Détails : `docs/depannage.md`. Mise à jour de l'outil :
`docs/mise-a-jour.md` (les environnements ne sont jamais modifiés par une mise à jour de l'outil).

---

## Partie H — Checklists

Les checklists imprimables sont dans `checklists.md` (même dossier) : préparation matérielle, Ubuntu, installation de
Server Setup, environnement, sécurité, réseau, livraison au client, qualification physique.
