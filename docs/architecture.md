# Architecture — DentalOS Server Setup V1

## 1. Trois couches indépendantes

```
┌──────────────────────────── Couche 3 — Applications (leurs propres installateurs) ───────────────────────────┐
│  DentalOS Local (dentalos-install.sh A/B/C, Updater, PRA, selfcheck)   Sanad (sa procédure)   Autre…      │
├──────────────────────────── Couche 2 — Environnements isolés (Server Setup : app add) ───────────────────────┤
│  compte dentalos_local          │ compte sanad_app              │ compte <futur>                              │
│  UID/GID, subuid/subgid propres │ idem, plages disjointes       │ idem                                        │
│  dockerd rootless + socket      │ dockerd rootless + socket     │ …                                           │
│  pool 10.200.0.0/16             │ pool 10.201.0.0/16            │                                             │
│  ports 61000-61099, 10.249.64.x │ ports 61100-61199, 10.249.65.x│                                             │
│  plafonds user-<uid>.slice      │ plafonds                      │                                             │
│  /mnt/dentalos-backup/<id> 700  │ /mnt/dentalos-backup/<id> 700 │                                             │
│  dentalos-wait-addresses@<id>   │ (boucle locale : inutile)     │                                             │
├──────────────────────────── Couche 1 — Système commun (Server Setup : init, étapes 01-13) ──────────────────┤
│  Ubuntu 24.04 · mises à jour de sécurité · SSH durci · UFW · NTP/fuseau · journal · Tailscale (svc: par app) │
│  stockage (SSD externe par UUID) · outils de diagnostic · registre /etc/dentalos-server                       │
└───────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

Server Setup prépare les couches 1 et 2. Il n'installe **jamais** une application sans demande explicite, et il
n'installe jamais DentalOS Local lui-même (il affiche la commande de son installateur).

## 2. Code

| Chemin | Rôle |
|---|---|
| `bin/dentalos-server-setup` | point d'entrée (interface terminal, commandes, codes de retour) |
| `bin/dentalos-server-check` | diagnostic (= `dentalos-server-setup check`) |
| `lib/common.sh` | sortie, simulation (`act`, `write_file`), journal, verrou, état de reprise, contrôles, JSON |
| `lib/config.sh` | schéma de configuration v1 (lecture sans exécution, validation) |
| `lib/registry.sh` | registre, allocations sans chevauchement, environnements non gérés, conflits |
| `lib/app.sh` | préparation / vérification / inventaire / plan de désinstallation / transmission |
| `lib/access.sh` | fiche d'accès client (Markdown + HTML) |
| `lib/witness.sh`, `tests/witness-app/` | application témoin (tests de coexistence) |
| `steps/NN-*.sh` | une étape = `step_NN_title`, `step_NN_apply` (modifications), `step_NN_check` (lecture seule) |
| `share/` | unité systemd d'ordre de démarrage, script d'attente, profil AppArmor |
| `tests/run.sh`, `tests/unit/` | tests unitaires (racine simulée, commandes remplacées) |
| `tests/lab/` | scénarios de recette en laboratoire (Ubuntu 24.04 jetable) |
| `tools/make-release.sh` | archive versionnée + `MANIFEST.sha256` + `COMMIT` |

Bash 5 et outils de base d'Ubuntu uniquement (pas de dépendance avant l'étape 03 ; JSON produit sans `jq`).

## 3. Principes de sûreté

1. **Simulation d'abord** : `--dry-run` imprime chaque modification ; `audit`/`check` ne modifient rien.
2. **Idempotence** : relancer ne duplique rien (comptes, plages, règles, montages, registre) ; un fichier non
   écrit par Server Setup n'est jamais écrasé (seuls `/etc/fstab` reçoit un ajout, après copie).
3. **Pas d'interruption non autorisée** : aucun redémarrage, aucun changement de version d'Ubuntu, needrestart en
   mode liste, démon Docker système préexistant jamais arrêté, reconfiguré ni mis à niveau (refus explicite).
4. **Pas de prise de contrôle** : un compte existant hors registre (Sanad, autres applications…) est refusé ; les
   environnements non gérés sont seulement détectés (inventaire, conflits).
5. **Jamais de commande Docker ambiguë** : toute commande vers un démon passe par `dss_as_user` (compte +
   `DOCKER_HOST` explicites) ; aucun `prune`, aucun nettoyage global (contrôle statique dans les tests).
6. **Anti-verrouillage** : SSH et pare-feu validés avant application, rechargés sans couper les sessions, retour
   arrière automatique à 10 min sauf confirmation ; console + mot de passe administrateur = secours.
7. **Secrets** : saisie masquée, fichiers 600 sur tmpfs effacés, jamais en argument, journal ni rapport.
8. **Verrou global** (`flock`) : deux préparations ne peuvent pas réserver les mêmes ressources.
9. **Étape réussie = toutes ses modifications réussies** : sinon elle est refaite par `resume`.

## 4. Démarrage d'un serveur préparé

```
boot → network.target → tailscaled (facultatif, jamais requis)
     → dentalos-wait-addresses@<app> (attend ≤ WAIT_ADDRESSES_TIMEOUT que BIND_ADDRESSES existent ; jamais d'échec)
     → user@<uid>.service (linger) → docker.service (utilisateur, rootless) → conteneurs (restart policies)
     → +90 s : selfcheck DentalOS Local (posé par son installateur) → réparation bornée du proxy si besoin
```

Aucune étape n'attend Internet ; Tailscale n'est qu'ordonné (After=), jamais requis : l'accès LAN démarre sans lui.
