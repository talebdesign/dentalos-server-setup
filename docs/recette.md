# Recette — DentalOS Server Setup

Statut de la version **1.0.0 : version finale, qualifiée pour une installation commerciale**. Son code d'exécution
(`bin/`, `lib/`, `steps/`) est identique à celui de la 1.0.0-rc.8, elle-même identique à la 1.0.0-rc.7 (corrective
après la qualification commune P5.8, requalifiée sans réserve en P5.9 sur VM Google Cloud : chaîne complète Server
Setup → DentalOS Installer → activation). La 1.0.0-rc.8 a été **qualifiée sur un serveur physique** (recette des
29-30/12/2026, HP ProDesk 600 G3 DM, SSD neuf, Ubuntu Server 24.04.5 installé manuellement, DentalOS Local
1.0.0-rc.4 activé) : aucun défaut de Server Setup, réserve : recette menée en Wi-Fi (le cabinet reste en Ethernet
filaire, adresse réservée). La 1.0.0 ajoute les manuels de l'édition 1.6 (aucune configuration matérielle imposée,
observations de la recette) et un seul changement d'outil de fabrication : `commercially_qualified` vaut `true` pour une
version stable dans `manifest.json`.

## Moyens

| Niveau | Outil | Environnement |
|---|---|---|
| Tests unitaires | `bash tests/run.sh` | racine système simulée, commandes remplacées, sans root (Git Bash et bash 5.2 d'Ubuntu 24.04) |
| Signature et distribution | `bash tests/release/run.sh` | clés de laboratoire jetables générées à chaque exécution |
| Parcours du technicien | `tests/lab/recette-rc.sh` | Ubuntu Server 24.04 vierge et jetable ; téléchargement servi par un serveur HTTP local reproduisant GitHub |
| Scénarios de coexistence | `tests/lab/scenarios.sh`, `tests/lab/docker-coexistence.sh` | machines jetables, applications témoins, données fictives |

## Couverture

- **Unitaires** : configuration (schéma, injection, version, permissions), allocations sans chevauchement, conflits,
  verdicts, JSON, simulation sans écriture, fichiers étrangers jamais écrasés, SSH (contenu, refus sans clé, clé
  privée refusée), pare-feu (jamais réinitialisé, serveur partagé, chemin SSH prouvé, règles SSH jamais retirées
  automatiquement), environnements (compte existant refusé, deux applications distinctes, relance sans duplication,
  verrous), fiche d'accès sans secret, assistants, diagnostic hors ligne, Ubuntu incompatible, contrôles statiques
  (commandes interdites, secrets en argument, Docker toujours explicite).
- **Signature et distribution** : version authentique ; archive, manifeste ou signature modifiés ; mauvaise clé ;
  empreinte incorrecte ; namespace ou signataire incorrect ; fichier manquant ; archive tronquée ou substituée ;
  version ancienne présentée comme récente ; archive signée contenant un lien, un `..` ou un fichier hors racine ;
  vérification sans réseau.
- **Laboratoire** : parcours complet du technicien, retour arrière automatique SSH et pare-feu après 10 minutes
  sans confirmation, environnements DentalOS Local / Sanad / personnalisé, plafonds effectifs, fiche d'accès, mise à
  jour de l'outil, relance idempotente, coexistence avec un Docker existant (`docker.io`, Docker officiel actif ou
  arrêté), multi-applications, conflits, interruptions, SSD externe virtuel absent, réseau tardif, Tailscale
  indisponible, redémarrage de la machine virtuelle.

Les résultats détaillés de chaque campagne sont joints à la release concernée (notes de version).

## Qualification physique (29-30/12/2026, sur la 1.0.0-rc.8)

Prouvé sur matériel réel : vérification et installation de l'outil ; configuration au clavier ; préparation complète
(13 étapes) ; SSH par clé, refus du mot de passe et de root, retour arrière automatique ; formatage du disque USB de
sauvegarde (refus sur le disque système), montage par UUID, débranchement (démarrage non bloqué, écriture refusée,
NOT READY) et rebranchement ; environnement DentalOS Local et second environnement témoin isolés ; installation et
activation réelles de DentalOS Local ; plafonds effectifs (mémoire, processeur) ; pare-feu (accès des applications,
port non déclaré bloqué) ; accès LAN avec le certificat local ; service Tailscale approuvé et refus depuis un appareil
non autorisé ; coupure secteur réelle (redémarrage seul, applications revenues) ; refus de Server Setup pendant une
opération DentalOS (verrou de mise à jour) ; diagnostic final sans échec.

Réserves : recette menée en Wi-Fi (le cabinet reste en Ethernet filaire, adresse réservée) ; coupure du Wi-Fi et
coupure d'Internet non rejouées sur matériel (démarrage sans Internet prouvé sur VM) ; reprise (PRA) et mise à jour
réduites sur matériel, prouvées sur VM (P5.8, P5.9). Aucune configuration matérielle n'est qualifiée en charge : les
plafonds sont des limites, et la consommation a été mesurée sur des serveurs DentalOS Local en service.
