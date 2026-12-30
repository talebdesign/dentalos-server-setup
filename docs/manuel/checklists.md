# Checklists — DentalOS Server Setup

Cabinet : ____________________ Serveur : ____________________ Technicien : ____________________ Date : __________

## 1. Préparation matérielle
- [ ] **Prérequis techniques** (manuel A.1 ; refus de l'outil sinon) : AMD64 x86-64-v2, ≥ 2 processeurs, mémoire visible ≥ 3,5 Gio, Ubuntu Server 24.04 LTS
- [ ] Matériel relevé : threads : ____ · AVX2 : ☐ oui ☐ non · mémoire : ____ Go · disque interne : ____ Go ☐ SSD ☐ HDD
- [ ] **Écarts aux recommandations** (16 Go, SSD 512 Go, ≥ 4 threads, AVX2, onduleur, disque externe 1 To) expliqués au propriétaire et acceptés : ☐ aucun ☐ notés sur la fiche
- [ ] Disque externe USB de sauvegarde **dédié** (HDD ou SSD, obligatoire pour DentalOS Local), étiqueté (n° de série : ________, taille : ____ Go)
- [ ] BIOS : Restore on AC Power Loss = Power On · UEFI · démarrage SSD interne · USB désactivé ensuite · mot de passe BIOS remis
- [ ] Onduleur : serveur + box branchés, autonomie mesurée : ____ min
- [ ] Câble Ethernet, ventilation dégagée, emplacement hors de portée du public

## 2. Préparation Ubuntu
- [ ] Ubuntu Server 24.04 LTS amd64 installé · OpenSSH · compte administrateur personnel (sudo)
- [ ] Partitionnement (exemples du manuel A.4) : SSD 512 Go : `/` ≈ 60 Gio, `/home` ≈ 240 Gio ; SSD 250 Go : `/` ≈ 40, `/home` ≈ 150 ; espace libre LVM conservé
- [ ] Serveur raccordé en Ethernet filaire (Wi-Fi non qualifié pour un cabinet)
- [ ] Réservation DHCP dans la box : adresse ________________ · réseau ________________
- [ ] Accès HTTPS sortant vers github.com, archive.ubuntu.com, download.docker.com, pkgs.tailscale.com ; pour DentalOS Local, dash.dentaloslocal.com et, en distribution connectée, ghcr.io (443/tcp)
- [ ] Proxy obligatoire sur le site ? ☐ non ☐ oui → DentalOS Local : ne pas installer avant correction (licences non prises en charge derrière proxy, manuel A.5)

## 3. Installation de Server Setup
- [ ] Version précise : ________ · empreinte officielle comparée sur la fiche de confiance **et** le site
- [ ] `ssh-keygen -Y verify` : Good signature · `sha256sum -c` : OK · `verify-release.sh` : VÉRIFICATION RÉUSSIE
- [ ] `verify` : intégrité vérifiée · `self-install` fait · menu `1` diagnostic lu

## 4. Préparation et sécurité
- [ ] Configuration (menu `c`) : clé personnelle de l'administrateur, réseau, SSD
- [ ] Préparation (menu `2`) terminée · verdict : ______________________
- [ ] Nouvelle connexion SSH par clé réussie · mot de passe refusé · root refusé · `ssh confirm` fait
- [ ] Pare-feu préparé ; après la recette des applications : `firewall enable`, accès testés depuis un poste du LAN, `firewall confirm` fait
- [ ] Mot de passe de console de l'administrateur défini et remis sous pli

## 5. Environnements
- [ ] DentalOS Local client : SSD de sauvegarde configuré **avant** l'environnement · clé SSH du technicien pour le compte
- [ ] Environnement ________ (profil ________) créé · `app verify` OK · plafonds : ____ / ____
- [ ] Environnement ________ (profil ________) créé · `app verify` OK · plafonds : ____ / ____
- [ ] `app conflicts` : aucun conflit · `app handoff` transmis à l'installateur de l'application

## 5 bis. Avant l'installateur DentalOS Local (chez un cabinet, pilote compris)
- [ ] Quatre conditions confirmées par l'éditeur : PV de recette physique · recette des licences · paquet PILOTE ou STABLE signé sur ce PV · Server Setup finale
- [ ] `dentalos-server-setup version` : ____________ · minimum du paquet (`jq -r '.delivery.compatibility.serverSetup' <paquet>/release.json`) : ____________
- [ ] Conforme (minimum `>=1.0.0` : version finale sans `-rc`, égale ou supérieure) · non conforme = **arrêt**, mise à jour de Server Setup, nouveau contrôle

## 6. Réseau et Tailscale
- [ ] Tailnet **du cabinet** (jamais un autre) · serveur enrôlé par clé à usage unique
- [ ] Services `svc:` définis et approuvés dans la console · commande Serve appliquée (boucle locale)
- [ ] Accès LAN de secours testé sans Tailscale

## 7. Livraison au client
- [ ] Fiche d'accès imprimée (menu `9`) · appareils invités et approuvés · procédure de révocation expliquée
- [ ] Rapport de conformité (menu `10`) joint · procès-verbal signé

## 8. Qualification physique (avant toute version STABLE)
- [ ] Redémarrage matériel : applications revenues seules
- [ ] Démarrage sans Internet : accès LAN fonctionnel
- [ ] Coupure secteur contrôlée (fenêtre autorisée) : redémarrage seul, aucune perte
- [ ] SSD externe débranché puis rebranché : démarrage normal, rien écrit sur le SSD interne, montage revenu
