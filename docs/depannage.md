# Guide de dépannage

Journal : `/var/log/dentalos-server/setup.log` (600). Rapports : `/var/log/dentalos-server/reports/latest.{txt,json}`.
État des étapes : `sudo dentalos-server-setup status`.

| Symptôme | Cause probable | Action |
|---|---|---|
| `ssh-keygen -Y verify` ne dit pas « Good … signature » | archive, `SHA256SUMS` ou `allowed_signers` altérés, ou mauvaise version | **ne rien exécuter** ; retélécharger ; comparer l'empreinte de la clé avec la fiche de l'éditeur ; signaler (SECURITY.md) |
| `sha256sum -c` : `FAILED` | téléchargement corrompu ou modifié | supprimer le dossier, retélécharger |
| `verify` : « fichiers modifiés ou manquants » (code 6) | copie extraite altérée | réextraire l'archive vérifiée |
| `curl` : 404 | numéro de version inexistant | vérifier la liste des versions publiées |
| `Étape NN en échec`, code 1 | réseau, dépôt, paquet | lire le journal, corriger, `sudo dentalos-server-setup resume` |
| code 5, « une autre exécution » | une préparation est en cours (verrou) | attendre ; ne jamais supprimer le verrou d'un processus vivant |
| code 3 dès l'étape 01 | prérequis matériel bloquant | rapport : architecture, x86-64-v2, mémoire, disque ; rien n'a été modifié |
| code 2 | configuration invalide | message : ligne, clé ; caractères `$ \` " ' \ ; | & < >` refusés |
| « n'a pas de clé SSH valide » (08) | clé absente, permissions (`~` ou `~/.ssh` ouverts en écriture) | `chmod 700 ~/.ssh; chmod 600 ~/.ssh/authorized_keys`, propriétaire = le compte |
| plus d'accès SSH après durcissement | test non fait avant `ssh confirm` | attendre 10 min (retour arrière automatique) ; sinon console : `sudo dentalos-server-setup ssh rollback` |
| plus d'accès après activation d'UFW | règle manquante | 10 min (désactivation automatique) ; console : `sudo dentalos-server-setup firewall rollback` |
| « UFW inactif (serveur partagé) » | protection : l'activation couperait d'autres services | `sudo dentalos-server-setup firewall plan`, décider, `FIREWALL_ENABLE_ON_SHARED=1` |
| « le compte X existe déjà hors du registre » | compte d'une autre application | choisir un autre `APP_USER` ; jamais de reprise d'un environnement existant |
| « opération DentalOS en cours (verrou …) » | installation / mise à jour / migration en cours | attendre la fin ; `dentalos-update.sh status` |
| « mettrait à niveau le moteur Docker SYSTÈME » | un Docker système sert d'autres applications | planifier avec leurs responsables ; rien n'a été installé |
| démon rootless injoignable | session systemd du compte absente | `sudo loginctl enable-linger <compte>` ; `sudo systemctl start user@<uid>` ; `sudo dentalos-server-setup app verify <id>` |
| autotest Compose en échec | image `busybox` injoignable (Internet), port pris | `app verify <id> --selftest` après correction |
| disque de sauvegarde « absent » | débranché, autre UUID | `storage disks`, rebrancher ; le serveur démarre quand même (`nofail`) |
| « non monté mais NON vide » | des sauvegardes ont été écrites sur le SSD interne | **ne rien supprimer** : déplacer après examen, avec le propriétaire |
| disque en lecture seule | erreurs du système de fichiers | démonter, `fsck` (hors service), remplacer si SMART dégradé |
| application injoignable après redémarrage | adresse LAN tardive | `journalctl -u dentalos-wait-addresses@<id>` ; DentalOS : `sh ~/dentalos/app/scripts/app.sh selfcheck --dry-run` (en compte de l'instance) |
| Tailscale « non enrôlé » | aucune clé fournie | l'administrateur du tailnet : clé à usage unique ; `sudo tailscale up --auth-key=file:<fichier 600>` |
| service `svc:` non servi | commande Serve non appliquée / non approuvée | `sudo dentalos-server-setup access-sheet <id>` (commandes) ; approbation dans la console |
| « REDÉMARRAGE NÉCESSAIRE » | noyau mis à jour | planifier avec le propriétaire, hors heures d'ouverture ; jamais automatique |

Accès de secours local : clavier + écran, compte administrateur et son mot de passe de console (remis au
propriétaire sous pli), `sudo dentalos-server-setup ssh rollback` / `firewall rollback`.
