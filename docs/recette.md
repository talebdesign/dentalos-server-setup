# Recette — DentalOS Server Setup

Statut de la version 1.0.0-rc.8 : **candidate de la recette physique**. Son code est identique à celui de la
1.0.0-rc.7 (corrective après la qualification commune P5.8, requalifiée sans réserve en P5.9 sur VM Google Cloud :
chaîne complète Server Setup → DentalOS Installer → activation) ; seule la documentation change (manuels technicien,
édition 1.4). La qualification sur un serveur physique vierge reste à faire (voir la dernière section) : elle n'est
**pas qualifiée pour une installation commerciale**, qui exige une version finale (1.0.0), fabriquée depuis le même
code après la recette physique réussie.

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

## Non couvert en laboratoire (qualification physique requise avant toute version stable)

Redémarrage matériel et coupure secteur réelle ; démarrage complet sans Internet ; formatage d'un vrai SSD USB ;
Tailscale avec un tailnet réel et des services approuvés ; installation réelle de DentalOS Local et qualification de
ses plafonds de ressources ; interface utilisée au clavier par un technicien.
