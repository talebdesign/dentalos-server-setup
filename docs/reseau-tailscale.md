# Réseau, pare-feu et Tailscale

## Principes

- **LAN d'abord** : chaque application exposée l'est sur l'adresse LAN exacte du serveur (jamais `0.0.0.0`),
  pour les seuls réseaux du cabinet ; cet accès ne dépend ni d'Internet ni de Tailscale.
- **Un tailnet par cabinet** : jamais d'accès transversal entre cabinets. Tailscale est un service système commun.
- **Un point d'accès logique par application** : un *Tailscale Service* `svc:<nom>` → `https://<nom>.<tailnet>`,
  servi depuis la **boucle locale** de l'application (`https+insecure://127.0.0.1:<PORT_BASE+BACKEND_PORT>`), donc
  sans dépendre de la présence de l'adresse Tailscale au démarrage.
- **Rien sur Internet** : aucun Funnel (contrôle bloquant), aucun port de routeur ouvert, PostgreSQL / Redis /
  Docker / services internes jamais exposés hors boucle locale (contrôle bloquant).

## Pare-feu (étape 09)

Règles générées (commentées `dss:…`) : SSH limité en débit depuis les réseaux du cabinet et via `tailscale0` ;
ports `EXPOSE` de chaque application depuis le LAN vers son adresse ; UDP 41641 (connexions Tailscale directes) depuis
le LAN. Défaut : entrées refusées, sorties autorisées, routage inchangé. IPv4 et IPv6 (`IPV6=yes`).

- **Quand** (`FIREWALL_ACTIVATION`) : `after-acceptance` (défaut) — l'étape 09 **prépare** les règles, UFW reste
  inactif (diagnostic `ufw-active` en WARN) ; le technicien l'active après la recette des applications (accès LAN,
  Tailscale, SSH) : `sudo dentalos-server-setup firewall enable` (menu **6 → 8**), avec tous les garde-fous ci-dessous,
  désactivation automatique après 10 min et `firewall confirm`. `during-setup` : activé dès l'étape 09 (rc.4/rc.5).
- UFW **jamais réinitialisé** ; s'il est actif : seules les règles manquantes sont ajoutées, défauts inchangés.
- Serveur partagé et UFW inactif : **pas d'activation** sans `FIREWALL_ENABLE_ON_SHARED=1` après `firewall plan`
  (qui liste les services exposés que l'activation couperait).
- Jamais activé sans chemin SSH prouvé (règle SSH utilisable, session en cours couverte).
- Vérification des règles **effectives** dans le noyau (`iptables`/`ip6tables`), pas seulement dans UFW.
- Docker rootless publie par un processus hôte : UFW le filtre. Le Docker **système** contourne UFW : ses ports
  publiés sont signalés.
- Le trafic du tailnet est accepté par la chaîne de tailscaled avant UFW : l'accès via Tailscale est gouverné par
  les **ACL / grants du tailnet** (console), pas par UFW.

## Registre des ports et réseaux

Chaque application reçoit un bloc de 100 ports (`61000-64900`, hors plage éphémère ; DentalOS Local : `57400-57499`,
base standard, s'il est libre, sinon un bloc de ce pool), un préfixe `10.249.x` pour ses
réseaux internes fixes, un pool `10.2xx.0.0/16` pour les réseaux créés par son démon. Les blocs des instances
DentalOS existantes (profils `instance.env`) et les ports en écoute sont exclus. `app list`, `app conflicts`.

**Ports éphémères.** `57400-57499` est **dans** la plage où le noyau choisit le port local des connexions sortantes
(`ip_local_port_range`, Ubuntu `32768-60999`) : au démarrage d'un service, un port du bloc peut, rarement, être déjà
occupé par une connexion sortante. Protection : réserver le bloc (`net.ipv4.ip_local_reserved_ports`). C'est un réglage
**global** du serveur : Server Setup ne l'applique jamais ; il le signale (préparation de l'environnement, contrôle
`ephemeral-ports` en WARN) et affiche la commande, qui ajoute le bloc aux réservations existantes
(`/etc/sysctl.d/60-dentalos-reserved-ports.conf`), à lancer par l'administrateur s'il le décide. Ce fichier fige la
liste du moment : un fichier `sysctl.d` de numéro plus élevé qui fixe la même clé l'emporterait. Tant que le bloc n'est
pas réservé, le diagnostic reste en READY WITH WARNINGS.

## Proxy sortant (facultatif)

Connexion HTTPS directe par défaut. `HTTPS_PROXY=http://<hôte>:<port>` (sans identifiants) : utilisé par les
téléchargements de Server Setup, APT (dont les mises à jour automatiques), le démon Docker rootless de chaque compte
et tailscaled ; jamais pour la boucle locale ni `LAN_SUBNETS` (exclusions supplémentaires : `NO_PROXY`). Pour les
démons déjà lancés, un changement s'applique à leur prochain redémarrage ; `HTTPS_PROXY` vidé : fichiers retirés. Le
fichier du démon Docker d'un compte est écrit (ou retiré) à la préparation de son environnement : après un changement
de `HTTPS_PROXY`, relancer `app add` de chaque environnement ; celui de tailscaled, à l'étape 12.
Le proxy n'est pas transmis à l'intérieur des conteneurs : pour DentalOS Local, il couvre les images (démon Docker),
mais pas encore les licences ; ne pas installer DentalOS Local sur un site à proxy obligatoire avant correction (guide
du technicien DentalOS Local § 0 bis).
Diagnostic : `net-proxy` (INFO).

## Tailscale (étape 12)

Installation depuis `pkgs.tailscale.com` (clé `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868` vérifiée).
Enrôlement **seulement** avec une clé à usage unique fournie par l'administrateur du tailnet du cabinet, saisie
masquée ou fichier root 600, transmise par `--auth-key=file:` puis effacée ; `--ssh=false`.

Commandes **affichées** (jamais exécutées) par application — la création du service, son approbation et les ACL
se font dans la console du cabinet, avec son autorisation :

```sh
sudo tailscale serve --service=svc:<nom> --https=443 https+insecure://127.0.0.1:<port boucle locale>
sudo tailscale serve status
sudo tailscale serve --service=svc:<nom> --https=443 off      # retour arrière de CE service ; jamais « serve reset »
```

Ajouter `--bg` après `serve` dans la première commande pour qu'elle reste active une fois le terminal fermé
(`sudo tailscale serve --bg --service=…`) ; le premier accès au service peut prendre environ 20 s (émission du
certificat).

## Livraison des accès au client

`sudo dentalos-server-setup access-sheet <id>` → fiche Markdown + HTML imprimable (`/var/log/dentalos-server/reports/`) :

1. lien officiel d'installation de Tailscale (`https://tailscale.com/download`) ;
2. enrôlement : **invitation** de l'utilisateur par l'administrateur du tailnet du cabinet, puis approbation ;
3. adresse HTTPS définitive (`https://<service>.<tailnet>`) ;
4. adresse LAN de secours (`https://<adresse LAN>:<port>`) ;
5. instructions Windows, macOS, iOS, Android ;
6. certificat local (adresse LAN : autorité du cabinet, `install-dentalos-ca.cmd`) ;
7. révocation (retrait de l'appareil ou de l'utilisateur dans la console, désactivation du compte applicatif).

La fiche ne contient aucun mot de passe ni aucune clé ; elle précise que l'application n'est pas publique.
Invitation ≠ clé d'enrôlement du serveur ≠ adresse de l'application. Aucune clé permanente n'est remise au client.
