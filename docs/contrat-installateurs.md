# Contrat avec les installateurs d'applications

Server Setup prépare l'environnement ; l'installateur de chaque application (DentalOS Local, Sanad, autre)
installe l'application, sous le compte préparé, sans droits root.

## Ce que Server Setup garantit dans un environnement

| Élément | Garantie |
|---|---|
| Compte | nouveau compte dédié, mot de passe verrouillé, dossier 700, **aucun** sudo, hors des groupes `docker`/`sudo`/`adm`/`lxd`, clé SSH du technicien si fournie |
| Identité | UID/GID uniques ; plages subuid/subgid de 65 536 disjointes de toutes les autres |
| Docker | démon rootless propre (`/run/user/<uid>/docker.sock`), démarré au boot (linger), pool d'adresses `10.2xx.0.0/16` propre, journaux bornés ; Docker Compose ≥ 2.24.4 et buildx |
| Prérequis système | `rootlesskit` du paquet, profil AppArmor si nécessaire, `nf_tables`, `uidmap`, `git curl jq openssl perl sha256sum ss` |
| Réseau | bloc de 100 ports réservé, préfixe `10.x.y` libre pour les réseaux internes fixes, adresses de publication attendues au démarrage (attente bornée, jamais bloquante) |
| Ressources | `MemoryMax`, `CPUQuota`, `TasksMax` sur `user-<uid>.slice` |
| Sauvegardes | dossier 700 du compte sur le SSD externe (si configuré) |
| Accès | règles UFW des ports exposés ; commandes Tailscale Serve vers la **boucle locale** de l'application |

Server Setup ne lit ni n'écrit jamais les fichiers, `.env`, conteneurs, volumes ou sauvegardes de l'application, et
ne modifie pas un environnement pendant qu'un verrou d'installation, de mise à jour ou de migration de DentalOS
Local est tenu (`~/dentalos/.install/.install.lock`, `.migrate.lock`, `update/.lock`).

## Paramètres transmis : `~<compte>/.config/dentalos-server/handoff.env`

Fichier 644 appartenant au compte, sans secret, format `CLÉ=valeur` :

```
DSS_HANDOFF_VERSION=1
DSS_APP_ID=…            DSS_APP_KIND=dentalos-local|sanad|generic|witness      DSS_USER=…
DSS_PORT_BASE=…         DSS_PORT_END=…           DSS_SUBNET_PREFIX=10.x.y       DSS_DOCKER_POOL=10.2xx.0.0/16
DSS_BIND_ADDRESSES=…    DSS_TAILSCALE_SERVICE=svc:…   DSS_PUBLIC_URL=https://<service>.<tailnet>
DSS_BACKUP_DIR=…        DSS_MEMORY_MAX=…         DSS_CPU_QUOTA=…
```

`sudo dentalos-server-setup app handoff <id>` affiche aussi les commandes de l'installateur avec ces valeurs.

## DentalOS Local

Les versions de l'installateur qui la prennent en charge lisent directement ce fichier :
`dentalos-install.sh init-profile --from-handoff` (lu, jamais exécuté ; propriétaire, droits, version, type
d'application et compte contrôlés ; une option contradictoire de la ligne de commande est refusée ; tous les ports du
profil doivent être dans le bloc réservé). Pour une version antérieure, mêmes valeurs à la main : `--instance
<DSS_APP_ID> --port-base <DSS_PORT_BASE> --subnet-prefix <DSS_SUBNET_PREFIX> --bind-public <première
DSS_BIND_ADDRESSES> --public-url <DSS_PUBLIC_URL> --tailscale-service <DSS_TAILSCALE_SERVICE sans « svc: »>
--user-memory-max <DSS_MEMORY_MAX> --user-cpu-quota <DSS_CPU_QUOTA>`. Puis `preflight` et `install --mode …` (modes
inchangés). Le script de préparation administrateur de l'installateur n'est pas à relancer : son résultat est celui que
contrôle le `preflight`. Le service Tailscale de DentalOS Local est servi depuis sa boucle locale `PORT_BASE+53`
(commande affichée par l'installateur comme par Server Setup). En mode commercial, l'installateur exige le magasin
d'images containerd de Docker Engine (≥ 29 par défaut sur une installation neuve) : contrôle `<id>:image-store`.

## Sanad et applications personnalisées

L'installateur se connecte en SSH sous le compte, utilise `DOCKER_HOST=unix:///run/user/<uid>/docker.sock`,
publie ses ports dans `[DSS_PORT_BASE, DSS_PORT_END]` sur `127.0.0.1` ou sur `DSS_BIND_ADDRESSES` (jamais
`0.0.0.0`), place ses données sous le dossier du compte et ses sauvegardes dans `DSS_BACKUP_DIR`.
