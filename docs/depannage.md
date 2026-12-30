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
| « UFW préparé, non activé » (WARN) | `FIREWALL_ACTIVATION=after-acceptance` (défaut) : activation laissée au technicien | après la recette des applications : `sudo dentalos-server-setup firewall enable` (menu **6 → 8**), test d'une nouvelle connexion, `firewall confirm` |
| « UFW inactif (serveur partagé) » | protection : l'activation couperait d'autres services ; motifs : `sudo dentalos-server-setup app list` (colonne MOTIFS) ou `dentalos-server-check --json` (`reasons`) | `firewall plan`, décider, `FIREWALL_ENABLE_ON_SHARED=1` ; motif `listener` dû à un outil temporaire du technicien (serveur de test, `mosh-server`) : l'arrêter, puis relancer le diagnostic |
| « le compte X existe déjà hors du registre » | compte d'une autre application | choisir un autre `APP_USER` ; jamais de reprise d'un environnement existant |
| « opération DentalOS en cours (verrou …) » | installation / mise à jour / migration / sauvegarde quotidienne en cours | attendre la fin ; `dentalos-update.sh status` |
| « disque de sauvegarde externe obligatoire pour DentalOS Local » | `EXTERNAL_DISK_UUID` vide | brancher le SSD, `storage disks`, `EXTERNAL_DISK_UUID`, `step 11`, puis relancer ; laboratoire seulement : `BACKUP_EXEMPT=lab` |
| « BACKUP_MOUNT=… refusé » | point de montage non standard | remettre `/mnt/dentalos-backup` avec l'éditeur (configuration **et** ligne de `/etc/fstab`) |
| « SSH_PUBKEY_FILE obligatoire pour DentalOS Local » | aucune clé pour le compte | fournir la clé publique du technicien (`SSH_PUBKEY_FILE`) |
| « … existe déjà et appartient à … » (DentalOS Local) | dossier de sauvegarde d'un autre propriétaire | dossier d'un serveur précédent : `sudo dentalos-server-setup storage adopt <id>`, puis relancer `app add` ; refusé si le dossier contient des entrées d'un autre propriétaire ou des liens physiques ; sinon examiner, ne rien supprimer |
| « /etc/fstab monte le disque de sauvegarde sur … » | point de montage de `/etc/fstab` ≠ `BACKUP_MOUNT` | rien n'a été modifié ; corriger les deux ensemble avec l'éditeur, puis `step 11` |
| `<id>:image-store` FAIL | `daemon.json` du compte sans magasin containerd | ajouter `"features": { "containerd-snapshotter": true }` à `~/.config/docker/daemon.json` du compte, puis redémarrer son démon hors activité |
| téléchargements en échec derrière un proxy | proxy obligatoire sur le site | `HTTPS_PROXY=http://<hôte>:<port>` (sans identifiants), relancer l'étape (APT : 02 ; tailscaled : 12) et `app add` de chaque environnement (démon Docker) ; démons déjà lancés : appliqué à leur prochain redémarrage |
| « mettrait à niveau le moteur Docker SYSTÈME » | un Docker système sert d'autres applications | planifier avec leurs responsables ; rien n'a été installé |
| démon rootless injoignable | session systemd du compte absente | `sudo loginctl enable-linger <compte>` ; `sudo systemctl start user@<uid>` ; `sudo dentalos-server-setup app verify <id>` |
| autotest Compose en échec | image `busybox` injoignable (Internet), port pris | `app verify <id> --selftest` après correction |
| disque de sauvegarde « absent » / « NON monté » (NOT READY avec DentalOS Local) | débranché, autre UUID, rebranché à chaud | `storage disks`, rebrancher, `sudo mount -a`, puis `dentalos-server-check` ; le serveur démarre quand même (`nofail`) |
| « non monté mais NON vide » | des sauvegardes ont été écrites sur le SSD interne | **ne rien supprimer** : déplacer après examen, avec le propriétaire |
| disque en lecture seule | erreurs du système de fichiers | démonter, `fsck` (hors service), remplacer si SMART dégradé |
| application injoignable après redémarrage | adresse LAN tardive | `journalctl -u dentalos-wait-addresses@<id>` ; DentalOS : `sh ~/dentalos/app/scripts/app.sh selfcheck --dry-run` (en compte de l'instance) |
| « Too many authentication failures » | le client SSH présente d'autres clés avant la bonne (`MaxAuthTries 4`) | `ssh -o IdentitiesOnly=yes -i <clé> …` ; après 5 échecs en 10 min, adresse bannie 1 h (fail2ban) : console, `sudo fail2ban-client set sshd unbanip <adresse>` |
| connexions SSH refusées par rafales depuis le LAN | règle UFW `limit` du port 22 (6 connexions en 30 s) | espacer les connexions, réutiliser une session, ou passer par Tailscale (`tailscale0`) |
| Tailscale « non enrôlé » | aucune clé fournie | l'administrateur du tailnet : clé à usage unique ; `sudo tailscale up --auth-key=file:<fichier 600>` |
| service `svc:` non servi | commande Serve non appliquée / non approuvée | `sudo dentalos-server-setup access-sheet <id>` (commandes) ; approbation dans la console |
| « REDÉMARRAGE NÉCESSAIRE » | noyau mis à jour | planifier avec le propriétaire, hors heures d'ouverture ; jamais automatique |

Accès de secours : console locale (clavier + écran, compte administrateur et son mot de passe de console, remis au
propriétaire sous pli) ; retours arrière automatiques de 10 min sans confirmation (SSH, pare-feu) ; SSH par
`tailscale0` (règle SSH dédiée, `SSH_FROM` avec `tailscale`, défaut) si le LAN est coupé. Puis `sudo dentalos-server-setup ssh rollback` / `firewall rollback`.

L'étape 11 détecte désormais une ligne `/etc/fstab` du disque de sauvegarde qui pointe vers un autre point de montage
que `BACKUP_MOUNT` (défaut DSS-D01 des rc.4/rc.5, qui ne le voyaient pas).
