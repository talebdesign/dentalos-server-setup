# Mode non interactif et codes de sortie

Le parcours principal est **manuel** (menu). Pour un usage technique (scripts, automatisation future), toutes les
fonctions existent en ligne de commande, sans question :

```sh
sudo dentalos-server-setup --non-interactive --config /etc/dentalos-server/server.conf init     # 13 étapes
sudo dentalos-server-setup --non-interactive --config /etc/dentalos-server/server.conf resume   # reprise
sudo dentalos-server-setup --non-interactive --config /etc/dentalos-server/server.conf step 09  # une étape
sudo dentalos-server-check --json                                                               # rapport JSON
```

- Aucune question ; les secrets ne viennent que de fichiers root 600 désignés par la configuration
  (`TAILSCALE_AUTHKEY_FILE`) ; pas de mot de passe de console (`ADMIN_SET_PASSWORD=keep`).
- Sans opérateur pour tester une nouvelle connexion : `SSH_AUTO_CONFIRM=1` / `FIREWALL_AUTO_CONFIRM=1` suppriment le
  retour arrière automatique **après** les validations (`sshd -t`, accès par clé, chemin SSH prouvé). Sinon le
  durcissement est annulé après 10 minutes et le code 4 est renvoyé. Ne pas les utiliser en interactif.
- Le pare-feu n'est activé par l'étape 09 qu'avec `FIREWALL_ACTIVATION=during-setup` (défaut `after-acceptance` :
  règles préparées, activation par `firewall enable` après la recette), puis seulement avec `--yes` ou
  `FIREWALL_AUTO_CONFIRM=1`, et jamais sur un serveur partagé sans `FIREWALL_ENABLE_ON_SHARED=1`.
- Jamais `init` sur un serveur partagé existant : `app add` seulement.
- Changement de réseau (préparation en atelier, livraison au cabinet) : mettre à jour `LAN_SUBNETS` /
  `SERVER_LAN_IP`, puis `step 09` (retire les seules règles Server Setup devenues obsolètes) et `app add` de chaque
  environnement exposé.

## Codes de sortie

| Code | Sens |
|---|---|
| 0 | terminé ; diagnostic READY |
| 10 | diagnostic READY WITH WARNINGS (réserves dans le rapport) |
| 4 | action humaine requise : confirmation SSH ou pare-feu en attente |
| 3 | NOT READY : prérequis bloquants (à l'étape 01 : rien n'a été modifié) |
| 5 | une autre exécution tient le verrou (réessayer plus tard) |
| 1 | une étape a échoué : corriger, puis `resume` (les étapes faites ne sont pas refaites) |
| 2 | usage ou configuration invalide |
| 6 | intégrité de la copie (`verify`) en défaut |

État de reprise : `/var/lib/dentalos-server/state/steps.env`. Une étape n'est « faite » que si toutes ses
modifications ont réussi. Schéma de configuration : [configuration.md](configuration.md) (version 1 ; un changement
incompatible = version 2).
