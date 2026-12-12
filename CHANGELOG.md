# Changelog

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
