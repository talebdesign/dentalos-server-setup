# Guide du technicien — préparer un serveur

Durée indicative : 20 à 40 min (selon les mises à jour), hors installation de l'application.
Aucune connaissance avancée de Linux ou de Docker n'est nécessaire : suivre les étapes, lire les messages.

## Avant de partir

- [ ] Serveur conforme ou proche de la référence (x86-64, Core i5, 16 Go, SSD 512 Go, SSD externe 1 To, Ethernet
      Gigabit, onduleur) — un écart n'est pas bloquant en soi : le contrôle matériel le dira.
- [ ] Ubuntu Server **24.04 LTS** installé (ISO officielle ou ISO du cabinet), compte administrateur créé, réseau
      avec accès Internet.
- [ ] Votre **clé SSH publique personnelle** (`ssh-keygen -t ed25519 -C "<prénom>-<cabinet>"`) : un fichier `.pub`.
      Jamais la clé privée sur le serveur ni dans un dossier partagé ; jamais une clé commune à plusieurs clients.
- [ ] L'**empreinte de la clé de signature** des versions, reçue de l'éditeur (fiche technicien).
- [ ] Si Tailscale : une clé d'enrôlement **à usage unique, taguée**, créée par l'administrateur du tailnet **du
      cabinet** (jamais d'un autre cabinet), à saisir au clavier.

## 1. Télécharger, vérifier, installer l'outil

Suivre [installation.md](installation.md) §§ 1 à 4 (téléchargement d'une version précise, signature, empreintes,
`verify`, `self-install`), puis :

```sh
sudo dentalos-server-setup checklist           # liste de contrôle MANUELLE (BIOS, onduleur) : la cocher
sudo dentalos-server-setup                     # menu
```

Le menu suffit pour tout le parcours : **1** diagnostic → **c** configuration (assistant) → **2** préparation →
**5**/**6** confirmations → **3** environnements → **9** fiches d'accès → **10** rapport. Les sections suivantes
donnent les commandes équivalentes, sans menu.

## 2. Configurer

```sh
sudo install -d -m 755 /etc/dentalos-server/apps.d
sudo dentalos-server-setup configure            # assistant (valeurs détectées) — ou copier examples/server.conf.example
sudo cp /opt/dentalos-server-setup/current/examples/apps.d/cabinet-exemple.conf /etc/dentalos-server/apps.d/<id>.conf
sudo nano /etc/dentalos-server/server.conf     # réseau, clé publique, disque, Tailscale, APPS=<id>
sudo dentalos-server-setup storage disks       # UUID du SSD externe → EXTERNAL_DISK_UUID
```

## 3. Simuler, puis appliquer

```sh
sudo dentalos-server-setup --dry-run init      # lire : rien n'est modifié
sudo dentalos-server-setup init                # [01/13] … [13/13], questions : mot de passe de console, Tailscale, pare-feu
```

Le contrôle matériel (01) passe en premier : en cas de prérequis bloquant, **rien n'est modifié** (NOT READY).

## 4. Confirmer SSH et le pare-feu (10 minutes)

Garder la session ouverte. Depuis votre poste, ouvrir une **nouvelle** connexion :

```sh
ssh -i ~/.ssh/<votre clé> dentalos-admin@<adresse LAN>     # doit réussir
ssh -o PubkeyAuthentication=no dentalos-admin@<adresse>    # doit être refusée
```

Puis `sudo dentalos-server-setup ssh confirm` et `sudo dentalos-server-setup firewall confirm`. Sans confirmation,
tout revient automatiquement en arrière après 10 minutes.

## 5. Diagnostic et livraison

```sh
sudo dentalos-server-check                     # READY / READY WITH WARNINGS / NOT READY + rapports
sudo dentalos-server-setup app handoff <id>    # commandes de l'installateur DentalOS (valeurs réservées)
sudo dentalos-server-setup access-sheet <id>   # fiche d'accès client (imprimable, sans secret)
```

Installer DentalOS Local **par son installateur**, connecté en SSH comme le compte de l'application (pas `su`).
Après l'installation : `sudo dentalos-server-check` de nouveau, puis remettre au propriétaire la fiche d'accès et,
sous pli séparé, le mot de passe de console.

## 6. Ajouter une application plus tard

```sh
sudo dentalos-server-setup app add /etc/dentalos-server/apps.d/<nouvelle>.conf
sudo dentalos-server-setup app list            # inventaire : comptes, plages, ports, sous-réseaux, services
sudo dentalos-server-setup app conflicts
```

L'ajout ne touche à aucune autre application (comptes, ports, réseaux, sauvegardes distincts).

## Interface interactive

`sudo dentalos-server-setup` sans argument : menu (audit, simulation, préparation, reprise, diagnostic, ajout
d'application, inventaire, fiche d'accès, confirmations, liste de contrôle).

## Ce que vous ne devez jamais faire

`tailscale serve reset` · `docker system prune` · `ufw reset` · ajouter un compte au groupe `docker` · donner
`sudo` à un compte d'application · formater un disque sans `storage format` · supprimer une sauvegarde ·
redémarrer un serveur en service sans l'accord du propriétaire · copier une clé privée.
