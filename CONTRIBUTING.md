# Contribuer

Merci de votre intérêt. Les contributions sont acceptées sous licence Apache 2.0 (section 5 de la licence).

## Règles du code

- Bash 5 et outils standard d'Ubuntu Server 24.04 uniquement ; aucune dépendance avant l'étape 03.
- Une étape = `step_NN_title`, `step_NN_apply` (modifications, toujours via `act` / `write_file` / `dss_mkdir`,
  donc simulables), `step_NN_check` (lecture seule, résultats via `chk`).
- Jamais de commande Docker sans compte et socket explicites (`dss_as_user`) ; jamais de `prune`, de `ufw reset`,
  de `tailscale serve reset`, de redémarrage ; jamais d'écrasement d'un fichier non écrit par l'outil.
- Aucun secret en argument, en journal ou en rapport ; les fichiers de configuration sont lus, jamais exécutés.
- Messages destinés au technicien en français ; commentaires du code en anglais.

## Tests

```sh
bash tests/run.sh            # tests unitaires : racine simulée, commandes remplacées, sans root
```

Les scénarios de recette (`tests/lab/scenarios.sh`) ne se lancent que sur une machine **jetable**, jamais sur un
serveur en service. Toute correction ajoute un test de non-régression.

## Proposer une modification

1. Ouvrir une *issue* décrivant le besoin (sans donnée réelle, sans secret).
2. Branche dédiée, commits explicites, `bash tests/run.sh` vert.
3. *Pull request* : décrire l'effet sur un serveur déjà préparé (idempotence) et sur les environnements existants.

Les vulnérabilités suivent [SECURITY.md](SECURITY.md), pas les *issues* publiques.
