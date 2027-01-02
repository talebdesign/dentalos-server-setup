# Changelog

## Documentation du 2027-01-02 — après la 1.0.0 (sans nouvelle version logicielle)

Documentation seule ; code, paquet signé 1.0.0 et tag `v1.0.0` inchangés.
- Fiche de confiance (datée du 2026-12-31, même empreinte `SHA256:+E2n4CISCn6ykDE225hVYouU7kqIUV9w6Lf4tUSIloQ`) et
  manuel B.3, édition 1.7 : la 1.0.0-rc.4 est la **seule version publiée** signée avec l'ancienne clé ; toute version à
  partir de la 1.0.0 signée avec elle est à refuser.

## 1.0.0 — 2026-12-30

Version finale, **qualifiée pour une installation commerciale** : la 1.0.0-rc.8 a été qualifiée sur un serveur physique
(recette des 29-30/12/2026 avec DentalOS Local 1.0.0-rc.4 activé ; aucun défaut de Server Setup ; réserve : recette en
Wi-Fi). **Code d'exécution identique à la 1.0.0-rc.8** (`bin/`, `lib/`, `steps/`). Schéma de configuration v1,
`handoff.env` v1, codes de sortie et contrôles inchangés.
- **Nouvelle clé de signature** : `SHA256:+E2n4CISCn6ykDE225hVYouU7kqIUV9w6Lf4tUSIloQ` (2026-12-30), seule acceptée à
  partir de cette version. Elle remplace la clé du 2026-12-12 (`SHA256:l15z2yB28clE8//+XiqwFzCmyM6vTlkil3RWpA6dP6M`),
  retirée sans compromission (phrase secrète perdue) ; la 1.0.0-rc.4 se vérifie toujours avec le
  `keys/allowed_signers` de son tag. Fiche de confiance, `SECURITY.md` et page sécurité de `dentaloslocal.com` mises à
  jour : comparer l'empreinte avec la **nouvelle** fiche.
- Fabrication : `manifest.json` déclare `"commercially_qualified": true` pour une version stable (`false` pour une
  version `-rc`) ; seul changement de `tools/make-release.sh`.
- Manuels du technicien, édition 1.6 : connexion SSH avec `-o IdentitiesOnly=yes` (symptôme « Too many authentication
  failures », bannissement fail2ban de 1 h et débannissement) ; règle `limit` du pare-feu pour les connexions SSH
  répétées depuis le LAN ; `--bg` à ajouter à la commande `tailscale serve` affichée, premier accès d'environ 20 s ;
  A.5 : changer l'adresse du serveur impose aujourd'hui de réinstaller DentalOS Local, donc adresse réservée avant
  l'installation. Mêmes ajouts dans `depannage.md` et `reseau-tailscale.md`.
- Manuel A.5 : flux sortants de DentalOS Local en 443/tcp, `dash.dentaloslocal.com` (licences) et, en distribution
  connectée seulement, `ghcr.io` (images) ; avertissement : derrière un proxy obligatoire, le proxy couvre les images
  mais pas encore les licences de DentalOS Local (correction côté DentalOS Local, lot K1-b). Même avertissement dans
  `reseau-tailscale.md` et la liste de contrôle.
- Manuel A.5 et liste de contrôle : Wi-Fi non qualifié pour un cabinet ; Ethernet filaire, adresse réservée dans la
  box.
- Manuels du technicien, édition 1.5 (décision de l'éditeur du 20/12/2026) : **aucune configuration matérielle
  imposée**. Le plancher de l'édition 1.4 (16 Go / 512 Go, 8 Go / 250 Go conditionnel, ≥ 4 threads, disque externe
  ≥ 250 Go) devient une recommandation ; seuls restent obligatoires les prérequis techniques que l'outil contrôle déjà
  (x86-64-v2, ≥ 2 processeurs, mémoire visible ≥ 3,5 Gio, espace disque minimal, carte réseau, Ubuntu Server
  24.04 LTS) et le disque externe de sauvegarde dédié pour DentalOS Local (protection des données). Sans AVX2,
  Cephalus IA est plus lent et non qualifié. Tout écart aux recommandations est expliqué au propriétaire et noté sur
  la fiche d'intervention. Les profils sont décrits comme des plafonds, avec la mesure de l'éditeur. Quatre conditions
  avant installation chez un cabinet et contrôle manuel de version inchangés.

## 1.0.0-rc.8 — 2026-12-18

Candidate de la recette physique. **Code identique à la 1.0.0-rc.7** (requalifiée en P5.9) : seuls la documentation,
`VERSION` et ce journal changent. Schéma de configuration v1, `handoff.env` v1, codes de sortie et contrôles inchangés.
- Manuels du technicien, édition 1.4 : plancher matériel obligatoire pour DentalOS Local chez un cabinet (x86-64-v2,
  ≥ 4 threads, AVX2 recommandé ; 16 Go / SSD 512 Go ; 8 Go / 250 Go seulement après qualification par l'éditeur ;
  disque externe HDD ou SSD ≥ 250 Go) et partitionnement d'un SSD de 250 Go ; quatre conditions avant toute
  installation chez un cabinet ; contrôle manuel obligatoire de la version de Server Setup avant l'installateur
  DentalOS (`dentalos-server-setup version` comparée au minimum du paquet) ; lecture des motifs « serveur partagé » et
  options après la commande (apports de la rc.7). Fiche d'intervention : versions, résultat du contrôle, matériel.
- Contrat des installateurs : ligne rc.8 et contrôle manuel de la version.

## 1.0.0-rc.7 — 2026-12-17

Version corrective issue de la qualification commune P5.8 (VM Google Cloud). Schéma de configuration v1,
`handoff.env` v1 et codes de sortie inchangés ; aucune nouvelle clé.
- **DSS-D03 corrigé — serveur faussement « PARTAGÉ »** : un compte qui n'a qu'une plage subuid (attribuée d'office
  par `useradd` sur Ubuntu 24.04 : compte `ubuntu` des images cloud, compte d'un technicien) n'est plus un
  « environnement non géré ». Un compte hors registre est un environnement s'il a : session persistante (linger), socket
  Docker rootless, profil DentalOS, données ou unités de conteneurs rootless (`~/.local/share/docker|containers`,
  `~/.config/containers`, unité utilisateur `docker.service`) avec une plage subuid, ou un service à l'écoute sur une
  adresse autre que la boucle locale. Le serveur est aussi partagé si un moteur de conteneurs système tourne (Docker apt
  ou snap, Podman, LXD). Inventaire et rapport JSON : nouveau champ `reasons` (motifs de la détection). Effets
  corrigés : politique de mise à jour `full` sur un serveur dédié, `firewall enable` sans `FIREWALL_ENABLE_ON_SHARED`.
  Limite : une application lancée sous un compte système (uid < 1000) n'est pas un « environnement » ; les services
  exposés sans règle restent signalés par `firewall plan` / `firewall enable` avant activation.
- **DSS-D04 corrigé — SSD absent** : disque de sauvegarde configuré mais absent, non monté, en lecture seule ou non
  inscriptible = `backup-disk` **bloquant** (NOT READY) s'il existe un environnement DentalOS Local non exempté
  (cohérent avec « SSD obligatoire ») ; sinon signalé comme avant. Messages : « le rebrancher, puis sudo mount -a ».
- **DSS-O01** : les options `--dry-run`, `--yes`, `--non-interactive` et `--no-color` sont aussi acceptées après la
  commande (`firewall enable --yes`). Documentation : SSD rebranché à chaud → `sudo mount -a` puis diagnostic.
- **DSS-D02** : la documentation et l'aide ne mentionnent plus l'ISO automatique ; prérequis : Ubuntu Server 24.04 LTS
  installé manuellement depuis l'ISO officielle Canonical.

## 1.0.0-rc.6 — 2026-12-13

Candidate consolidée : reprend les changements de la 1.0.0-rc.5 (**jamais publiée**, ci-dessous) et aligne Server
Setup sur les standards de DentalOS Local et sur les arbitrages de l'audit croisé. Schéma de configuration v1,
`handoff.env` v1 et codes de sortie inchangés ; nouvelles clés facultatives.
- **DentalOS Local** (`APP_KIND=dentalos-local`) : compte par défaut `dentalos_local` ; service Tailscale par défaut
  `svc:dentalos` si `TAILSCALE=install` ; une clé donnée **vide** (`EXPOSE=`, `TAILSCALE_SERVICE=`) signifie « aucun » ;
  la première adresse de `BIND_ADDRESSES` doit être l'adresse LAN (refus d'une adresse de `100.64.0.0/10`) ; bloc de
  ports `57400-57499` s'il est libre, sinon le premier bloc libre de `PORT_POOL` (annoncé). Autres profils inchangés.
  Ces défauts ne modifient jamais un environnement déjà enregistré (compte et service Tailscale du registre conservés).
- **SSD de sauvegarde obligatoire** pour DentalOS Local : sans `EXTERNAL_DISK_UUID`, ou avec un `BACKUP_MOUNT` autre
  que `/mnt/dentalos-backup`, la préparation s'arrête avant toute réservation. Exception de laboratoire seulement :
  `BACKUP_EXEMPT=lab` (journalisée, contrôle `<id>:backup-exempt`, commande de l'installateur avec `--lab 1`).
  Diagnostic : `backup-disk` et `<id>:backup-std` deviennent bloquants (FAIL).
- **Clé SSH obligatoire** pour le compte DentalOS Local (`SSH_PUBKEY_FILE` à la création ; environnement existant :
  fichier ou `authorized_keys` non vide) : l'installateur se lance dans une session SSH **directe** du compte.
- Dossier de sauvegarde existant appartenant à un autre compte : la préparation DentalOS Local s'arrête (au lieu
  d'un `DSS_BACKUP_DIR` vide). Nouvelle commande `storage adopt <id>` (menu Stockage → 6) : reprise, après
  confirmation tapée, du dossier laissé par un serveur précédent (propriétaire sans compte sur ce serveur).
- **DSS-D01 corrigé** : l'étape 11 compare le point de montage de la ligne `/etc/fstab` du disque de sauvegarde avec
  `BACKUP_MOUNT` et s'arrête sans rien modifier s'ils diffèrent ; contrôle `backup-fstab` en FAIL.
- **Pare-feu** : nouvelle clé `FIREWALL_ACTIVATION` — `after-acceptance` (défaut) : l'étape 09 prépare les règles
  sans activer UFW, activation par `firewall enable` (menu Réseau → 8) après la recette des applications, avec les
  mêmes garde-fous ; `during-setup` : comportement des rc.4/rc.5. Un UFW déjà actif reste
  actif (règles manquantes ajoutées, comme avant).
- Commandes affichées pour DentalOS Local : kit signé et paquet de version (`--release`), modes A et B ; plus de
  `git clone` ni de `--dentalos-ref`.
- Démon Docker de DentalOS Local : `daemon.json` avec `"features": { "containerd-snapshotter": true }` ; contrôle
  `<id>:image-store` bloquant.
- Verrous DentalOS : aussi `.backup.lock`, et dossier d'état du profil (`DLI_DIR_STATE` / `DLI_ROOT`).
- `handoff.env` v1 : `DSS_DOCKER_POOL` omis si `DOCKER_POOL=keep`. `manifest.json` : `compatibility.handoff_version`
  et renvoi vers la matrice [Compatibilité](docs/contrat-installateurs.md#compatibilite).
- Proxy sortant **facultatif** (`HTTPS_PROXY`, `NO_PROXY`) : téléchargements de l'outil, APT, démons Docker
  rootless, tailscaled ; connexion directe par défaut ; contrôle `net-proxy` (INFO).
- Documentation : ne jamais lancer `init` sur un serveur partagé existant (`app add`) ; accès de secours ; SSD
  branché avant de préparer un environnement DentalOS Local client.

## 1.0.0-rc.5 — 2026-12-13 (non publiée)

Version corrective, limitée à l'alignement du dossier de sauvegarde sur DentalOS Installer (standard STD-09 de
DentalOS Local : une instance client utilise exactement `/mnt/dentalos-backup/<compte Linux>`, tout autre dossier
est refusé).
- Étape 11 : le dossier de sauvegarde d'un environnement **DentalOS Local** sur le SSD externe porte le nom de son
  **compte** (`/mnt/dentalos-backup/dentalos_local`) et non plus celui de son identifiant (`/mnt/dentalos-backup/cabinet`
  en rc.4). Les autres applications (Sanad, personnalisées) gardent leur dossier au nom de l'identifiant, inchangé.
  Propriétaire le compte, mode 700, inchangés ; montage par UUID, `nofail` et point de montage immuable en l'absence du
  disque, inchangés.
- Environnement DentalOS Local préparé par une version antérieure : l'étape 11 met à jour le registre et `handoff.env`
  (`DSS_BACKUP_DIR`), et réessaie à chaque passage tant que `handoff.env` n'est pas aligné ; jamais pendant une
  opération DentalOS en cours (verrou) ; l'ancien dossier est conservé tel quel (jamais déplacé ni supprimé), signalé,
  et cité dans le plan de désinstallation. Un dossier existant qui appartient à un autre compte (ou à root et non vide)
  n'est jamais repris. La simulation annonce la mise à jour du registre et de `handoff.env`.
- Le registre et `handoff.env` sont aussi mis à jour quand le disque de sauvegarde est configuré après la création de
  l'environnement (en rc.4, `DSS_BACKUP_DIR` restait vide dans ce cas).
- Diagnostic : contrôles `<id>:backup-dir`, `<id>:backup-legacy`, `<id>:backup-handoff` (registre **et** `handoff.env`),
  `<id>:backup-std` (`BACKUP_MOUNT` autre que `/mnt/dentalos-backup` pour DentalOS Local).

## 1.0.0-rc.4 — 2026-12-11

Distribution autonome : Server Setup est téléchargé depuis les releases GitHub et lancé manuellement par le
technicien sur un Ubuntu Server 24.04 déjà installé (quelle que soit la méthode d'installation).
- Menu interactif cible (10 entrées) ; assistant de configuration (`configure`, valeurs détectées : administrateur,
  réseau, fuseau, disques USB) ; assistant d'environnement (`app new` : DentalOS Local, Sanad, personnalisé) avec
  simulation et confirmation ; chaque action du menu s'exécute isolément (un refus revient au menu).
- Diagnostic : route, DNS, accès HTTPS aux sources officielles ; inventaire de l'existant (comptes, SSH, Docker,
  environnements, pare-feu, Tailscale, LVM).
- Stockage : `storage layout` (disques, systèmes de fichiers, LVM, lecture seule), `storage lvm-help` (procédure
  d'extension affichée, jamais exécutée).
- Releases : `manifest.json`, `SHA256SUMS`, signatures OpenSSH `manifest.json.sig` et `SHA256SUMS.sig` (clé détenue par le mainteneur,
  `keys/allowed_signers`) ; outils `make-release.sh`, `sign-release.sh`, `new-signing-key.sh`, `make-public-repo.sh`.
- Licence Apache 2.0, NOTICE (marques « DentalOS Local » et « DentalOS »), SECURITY.md, CONTRIBUTING.md ; guides
  d'installation, de mise à jour et de création d'environnement ; mode non interactif documenté.

## 1.0.0-rc.3 — 2026-12-11

- Étape 01, disques : l'espace des données est mesuré sur le système de fichiers qui héberge les comptes applicatifs
  (`/home`, où vivent images, volumes, instantanés de mise à jour et données) **plus** l'espace libre de son groupe
  LVM ; `/` n'est contrôlé que pour le système (≥ 5 Gio bloquant, 10 conseillés) ; taille du disque **physique**
  (`lsblk`, à travers LVM/LUKS/RAID). Contrôle `disk-root-free` remplacé par `disk-system-free` et `disk-data-free`.

## 1.0.0-rc.2 — 2026-12-11

Corrections issues d'une recette en machine virtuelle (Ubuntu 24.04 neuf, premier démarrage sans opérateur) :
- SSH : sshd démarré à la demande (`ssh.socket`) — `/run/sshd` absent avant la première connexion faisait échouer
  `sshd -t/-T` (contrôle 08 bloquant à chaque premier démarrage) ; le dossier d'exécution est créé comme le fait `ssh.service`.
- RAM : seuils sur la mémoire réellement visible (machine « 4 Go » ≈ 3,8 Gio : avertissement, plus refus) ; messages
  avec la valeur mesurée. Schéma de configuration v1 et codes de sortie inchangés.

## 1.0.0-rc.1 — 2026-12-11

Première version candidate.

- 13 étapes de préparation, mode interactif, fichier de configuration (schéma v1), audit, simulation, reprise,
  diagnostic, ajout d'application ; codes de retour documentés.
- Registre local des environnements applicatifs : allocations sans chevauchement (subuid/subgid, blocs de ports,
  préfixes de sous-réseaux, pools Docker), environnements non gérés détectés et jamais modifiés, verrou global.
- Docker rootless par application (dépôt officiel, empreinte vérifiée), Compose ≥ 2.24.4 avec autotest réel.
- Boot Resilience BR3 : `dentalos-wait-addresses@<app>` (attente bornée, jamais bloquante).
- SSH (retour arrière automatique, révocation par `RevokedKeys`), UFW additif (jamais réinitialisé), fail2ban.
- Stockage : SSD externe par UUID, `nofail`, point de montage immuable, dossiers de sauvegarde par application.
- Tailscale : dépôt officiel, enrôlement par fichier, Services `svc:` sur la boucle locale (commandes affichées).
- DentalOS Server Check : rapport technicien + JSON `dentalos-server-check/1`.
- Fiche de livraison des accès au client (Markdown + HTML, sans secret).
- Contrat avec les installateurs d'applications ; `SSH_AUTO_CONFIRM` / `FIREWALL_AUTO_CONFIRM` pour un usage
  sans opérateur.
- Étape 09 : retrait des seules règles `dss:` devenues obsolètes (changement de réseau atelier → cabinet), après preuve
  d'un accès SSH ; UFW jamais activé sans accès SSH prouvé.
- Corrections de la QA indépendante (3 P0, 5 P1, 6 P2) et de la recette en laboratoire (fichier SSH mal joint, ordre
  BR3/`app add`, `act` strict, `hwclock`, socket 1660, faux conflit avec le profil DentalOS d'un compte géré, fiche
  d'accès sous bash 5.2, archive en 644/755).
- Tests : 53 tests unitaires (Git Bash et Ubuntu bash 5.2.21) ; 22 scénarios de recette (`tests/lab/scenarios.sh`).
