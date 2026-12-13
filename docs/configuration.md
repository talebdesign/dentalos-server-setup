# Configuration — schéma version 1

Deux sortes de fichiers, **sans aucun secret**, au format `CLÉ=valeur` (une par ligne, `#` = commentaire).
Ils sont **lus, jamais exécutés** : clé inconnue, version non prise en charge, fichier modifiable par d'autres que
son propriétaire, ou valeur contenant `$ \` " ' \ ; | & < >` ou un caractère de contrôle → refus (code 2).
Exemples : [`../examples/`](../examples/).

Les secrets (mot de passe de console de l'administrateur, clé d'enrôlement Tailscale) ne figurent **jamais** dans
ces fichiers : saisie masquée au terminal, ou **chemin** d'un fichier root 600 (`TAILSCALE_AUTHKEY_FILE`), lu par
`tailscale up --auth-key=file:…` (jamais en argument de processus) puis effacé s'il a été créé par l'outil.

## Serveur — `/etc/dentalos-server/server.conf` (644, root)

| Clé | Défaut | Rôle |
|---|---|---|
| `DSS_CONFIG_VERSION` | `1` | version du schéma (obligatoirement 1) |
| `SERVER_NAME` | vide | nom d'hôte attendu (information) |
| `TIMEZONE` | `Africa/Casablanca` | fuseau ; sur un serveur partagé, changé seulement s'il est encore `UTC` |
| `NTP_SERVERS` | vide (serveurs Ubuntu) | serveurs NTP, séparés par des virgules |
| `ADMIN_USER` | `dentalos-admin` | administrateur (sudo) ; conservé s'il existe |
| `ADMIN_PUBKEY_FILE` | vide | clé **publique** individuelle de l'administrateur |
| `ADMIN_SET_PASSWORD` | `ask` | `ask` : mot de passe de console saisi (masqué) s'il n'en a pas ; `keep` ; `0` |
| `TECH_USERS` | vide | `<compte>:<admin\|tech>:<clé.pub>`, … — `tech` = diagnostic en lecture seule, sans sudo |
| `UPDATE_POLICY` | `auto` | `auto` (full si dédié, security si partagé), `full`, `security`, `none` |
| `SECURITY_UPDATES_AUTO` | `1` | correctifs de sécurité automatiques, jamais de redémarrage automatique |
| `LAN_SUBNETS` | réseau de l'interface par défaut | réseaux du cabinet (CIDR) |
| `LAN_INTERFACE` | interface de la route par défaut | |
| `SERVER_LAN_IP` | adresse de cette interface | adresse LAN du serveur (réservation DHCP dans la box) |
| `SSH_PORT` | `22` | |
| `SSH_FROM` | `lan,tailscale` | origines SSH autorisées par le pare-feu : `lan`, `tailscale`, `any`, CIDR |
| `SSH_DISABLE_PASSWORD` | `1` | mots de passe SSH refusés (seulement si l'administrateur a une clé valide) |
| `SSH_ALLOW_GROUPS` | `0` | `1` : `AllowGroups dss-ssh` (chaque compte ayant une clé y est ajouté d'abord) |
| `SSH_AUTO_CONFIRM` | `0` | `1` (usage sans opérateur) : pas de retour arrière automatique de 10 min |
| `FAIL2BAN` | `1` | prison sshd (5 échecs / 10 min → 1 h) |
| `FIREWALL` | `ufw` | `ufw` ou `skip` |
| `FIREWALL_ACTIVATION` | `after-acceptance` | `after-acceptance` : l'étape 09 prépare les règles sans activer UFW, activé ensuite par `firewall enable` après la recette des applications (code 4 si UFW reste inactif) ; `during-setup` : activé dès l'étape 09 (comportement rc.4/rc.5, **non standard chez un client DentalOS Local**, STD-08) |
| `FIREWALL_ENABLE_ON_SHARED` | `0` | autorise l'activation d'UFW sur un serveur qui héberge déjà d'autres applications |
| `FIREWALL_AUTO_CONFIRM` | `0` | `1` (usage sans opérateur) : pas de désactivation automatique de 10 min |
| `TAILSCALE` | `install` | `install` ou `skip` |
| `TAILSCALE_HOSTNAME` | vide | nom du nœud |
| `TAILSCALE_TAGS` | vide | `tag:…` annoncés (clé d'enrôlement taguée) |
| `TAILSCALE_AUTHKEY_FILE` | vide | **chemin** d'un fichier root 600 contenant la clé (jamais la clé) |
| `TAILSCALE_ACCEPT_DNS` | `0` | MagicDNS sur le serveur |
| `TAILNET_NAME` | vide | `<nom>.ts.net` : sert à écrire l'adresse HTTPS définitive des applications |
| `EXTERNAL_DISK_UUID` | vide | UUID du système de fichiers du SSD de sauvegarde ; obligatoire pour préparer un environnement DentalOS Local (sauf `BACKUP_EXEMPT=lab`) |
| `BACKUP_MOUNT` | `/mnt/dentalos-backup` | point de montage ; obligatoire tel quel pour DentalOS Local (son installateur exige `/mnt/dentalos-backup/<compte>` ; toute autre valeur : préparation refusée) |
| `RETENTION_DAYS` | `90` | rétention visée (dimensionnement) |
| `DISK_WARN_PCT` / `DISK_CRIT_PCT` | `80` / `90` | seuils d'alerte des disques |
| `JOURNAL_MAX_USE` | `1G` | taille maximale du journal système |
| `APPS` | vide | applications préparées par `init` (`apps.d/<id>.conf`) |
| `WAIT_ADDRESSES_TIMEOUT` | `120` | attente maximale (s) des adresses au démarrage, ≤ 300 |
| `PORT_POOL` | `61000-64900` | blocs de 100 ports attribuables (hors plage éphémère Linux 32768–60999) |
| `SUBNET_POOL` | `10.249.64-10.249.250` | préfixes `10.x.y` attribuables (réseaux internes fixes des applications) |
| `HTTPS_PROXY` | vide (connexion directe) | proxy sortant facultatif `http://<hôte>:<port>`, **sans identifiants** : téléchargements de l'outil, APT (`/etc/apt/apt.conf.d/51dentalos-proxy`, aussi pour les mises à jour automatiques), démon Docker rootless de chaque compte (`~/.config/systemd/user/docker.service.d/50-dentalos-proxy.conf`), tailscaled (fichier complémentaire `50-dentalos-proxy.conf`) ; un changement s'applique au prochain redémarrage du démon concerné ; vidée : fichiers retirés |
| `NO_PROXY` | vide | exclusions supplémentaires (hôtes, domaines, réseaux, séparés par des virgules) ; `localhost`, `127.0.0.1`, `::1` et `LAN_SUBNETS` sont toujours exclus |

## Application — `/etc/dentalos-server/apps.d/<id>.conf` (ou `app add --id <id> CLÉ=valeur …`)

| Clé | Défaut (DentalOS / autre) | Rôle |
|---|---|---|
| `APP_ID` | obligatoire | identifiant (a-z, 0-9, -) ; = nom d'instance DentalOS |
| `APP_KIND` | `generic` | `dentalos-local`, `sanad`, `generic`, `witness` (application témoin) |
| `APP_USER` | `dentalos_local` / `APP_ID` avec `_` | compte Linux, **nouveau** : un compte existant hors registre est refusé |
| `APP_DESCRIPTION` | vide | libellé (fiche d'accès) |
| `SSH_PUBKEY_FILE`, `SSH_FROM` | vide | clé individuelle du technicien pour ce compte, origine autorisée ; clé **obligatoire** pour DentalOS Local (à la création ; ensuite, fichier ou `authorized_keys` existant) |
| `MEMORY_MAX`, `CPU_QUOTA`, `TASKS_MAX` | `6G` `250%` / `2G` `100%`, `4096` | plafonds systemd de tous les processus du compte |
| `PORT_BASE` | `auto` | bloc de 100 ports (multiple de 100) ; `auto` : DentalOS Local `57400` si ce bloc est libre, sinon (et autres profils) premier bloc libre de `PORT_POOL` |
| `SUBNET_PREFIX` | `auto` | préfixe `10.x.y` des réseaux internes fixes (DentalOS : `DLI_SUBNET_PREFIX`) |
| `DOCKER_POOL` | `auto` | pool `10.2xx.0.0/16` du démon rootless (`default-address-pools`) ; `keep` = défaut Docker |
| `EXPOSE` | `54/tcp:lan,64/tcp:lan` / vide | décalages du bloc ouverts au pare-feu (`lan`, `tailscale`) |
| `BIND_ADDRESSES` | adresse LAN si exposition LAN | adresses de publication (jamais `0.0.0.0`) ; attendues au démarrage ; DentalOS Local : la première est l'adresse LAN, jamais une adresse de `100.64.0.0/10` |
| `TAILSCALE_SERVICE` | `svc:dentalos` si `TAILSCALE=install` / vide | `svc:<nom>` : point d'accès logique de l'application ; un service déjà attribué à un autre environnement est refusé |
| `BACKEND_PORT` | `53` / vide | décalage du port **boucle locale** servi par Tailscale Serve |
| `BACKUP_DAILY_GB` | `0.2` / `0.1` | volume quotidien estimé (dimensionnement de la rétention) |
| `DISK_BUDGET_GB` | `80` / `20` | budget disque du compte (alerte) |
| `BACKUP_EXEMPT` | vide | `lab` : laboratoire sans SSD de sauvegarde, DentalOS Local seulement ; journalisé, **interdit chez un client** |

DentalOS Local : une clé donnée **vide** (`EXPOSE=`, `TAILSCALE_SERVICE=`) signifie « aucun » pour Server Setup (le
défaut ne s'applique qu'à une clé absente). DentalOS Installer respecte une valeur vide à partir de `93632e0` ; les
versions antérieures appliquent `svc:dentalos` en PROD : une seconde instance sur le même tailnet reçoit donc
`svc:<autre nom>`. Les défauts `APP_USER` et `TAILSCALE_SERVICE` ne changent jamais un environnement
déjà enregistré : ses valeurs du registre sont conservées.

## Registre — `/etc/dentalos-server/registry/<id>.env` (écrit par l'outil)

Identifiant, compte, UID/GID, dossier, plages subuid/subgid, socket Docker, bloc de ports, préfixe de
sous-réseau, pool Docker, exposition, adresses, service Tailscale, plafonds, dossier de sauvegarde, services
systemd, état (`reserved` → `prepared`), dates. Ne pas modifier à la main.

## Transmission à l'installateur — `~<compte>/.config/dentalos-server/handoff.env` (644)

Voir [`contrat-installateurs.md`](contrat-installateurs.md).
