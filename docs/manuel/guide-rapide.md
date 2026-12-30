# Guide rapide — DentalOS Server Setup

1. **Prérequis techniques** (manuel A.1) : x86-64-v2, ≥ 2 processeurs, ≥ 4 Go ; disque externe de sauvegarde dédié
   (DentalOS Local). Recommandé : 16 Go, SSD 512 Go, ≥ 4 threads, AVX2 ; un écart est expliqué au propriétaire et
   noté sur la fiche. **Ubuntu Server 24.04 LTS** installé, réseau Ethernet, réservation DHCP faite, compte
   administrateur sudo.
2. **Télécharger** (compte ordinaire) :
   ```sh
   V=<version>; B=https://github.com/talebdesign/dentalos-server-setup/releases/download/v$V
   mkdir -p ~/dentalos-server-setup && cd ~/dentalos-server-setup
   curl -fL --remote-name-all $B/dentalos-server-setup-$V.tar.gz $B/verify-release.sh $B/manifest.json $B/manifest.json.sig $B/CHANGELOG.md $B/SHA256SUMS $B/SHA256SUMS.sig
   curl -fL -o allowed_signers https://raw.githubusercontent.com/talebdesign/dentalos-server-setup/v$V/keys/allowed_signers
   ```
3. **Vérifier** (empreinte officielle : fiche de confiance + site dentaloslocal.com) :
   ```sh
   ssh-keygen -Y verify -f allowed_signers -I releases@dentalos-server-setup -n dentalos-server-setup -s SHA256SUMS.sig < SHA256SUMS
   # → « Good … with ED25519 key SHA256:… » : cette empreinte = empreinte officielle ?
   sha256sum -c SHA256SUMS
   bash verify-release.sh --fingerprint <empreinte officielle> --expect-version $V
   ```
   Un seul échec → **arrêter**.
4. **Installer et lancer** :
   ```sh
   cd dentalos-server-setup-$V && sudo bin/dentalos-server-setup verify && sudo bin/dentalos-server-setup self-install
   sudo dentalos-server-setup
   ```
5. **Menu** : `1` diagnostic → `c` configuration → `2` préparation (jamais sur un serveur partagé existant : `3`
   seulement) → nouvelle connexion SSH depuis votre poste, puis `5` confirmation → `7` SSD de sauvegarde (obligatoire
   avant DentalOS Local client) → `3` un environnement par application.
6. **Installer l'application** par son propre installateur, dans une session SSH **directe** du compte de
   l'environnement (`sudo dentalos-server-setup app handoff <id>` donne les commandes). DentalOS Local, **avant**
   `init-profile` : `dentalos-server-setup version` ≥ minimum du paquet (`jq -r '.delivery.compatibility.serverSetup'
   <paquet>/release.json`) ; chez un cabinet, version finale seulement (aucune `-rc`) ; sinon **arrêt** (manuel E.2). Après la recette : `6 → 8`
   activation du pare-feu, nouvelle connexion testée, `firewall confirm` → `9` fiche client → `10` rapport.
7. **Remettre** au propriétaire : fiche d'accès client, rapport `latest.txt`, procès-verbal de recette ; sous pli
   séparé : mot de passe de console de l'administrateur. Jamais de clé privée.

Secours : console, retours arrière automatiques de 10 min, SSH par Tailscale ; `sudo dentalos-server-setup ssh rollback` / `firewall rollback`.
