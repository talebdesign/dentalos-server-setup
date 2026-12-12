# Créer un environnement applicatif

Un environnement = tout ce qu'une application a pour elle seule : compte Linux (UID/GID), plages subuid/subgid,
démon Docker rootless et son socket, bloc de 100 ports, préfixe de sous-réseau, pool d'adresses Docker, plafonds
mémoire/CPU/tâches, dossier de sauvegarde, ordre de démarrage, règles de pare-feu, service Tailscale.

## Avec le menu (recommandé)

`sudo dentalos-server-setup` → **3. Ajouter un environnement applicatif** (ou `sudo dentalos-server-setup app new`) :

1. profil : **DentalOS Local**, **Sanad** ou **application personnalisée** (valeurs par défaut adaptées, toutes
   modifiables) ;
2. identifiant, compte Linux (toujours un **nouveau** compte), libellé, plafonds, ports exposés au réseau du
   cabinet, port de boucle locale servi par Tailscale, service Tailscale ;
3. clé publique SSH du technicien pour ce compte (l'installateur de l'application se lance en SSH sous ce compte) ;
4. **simulation** affichée, puis confirmation.

| Profil | Compte proposé | Plafonds | Exposé au LAN | Boucle locale (Tailscale) |
|---|---|---|---|---|
| DentalOS Local | `dentalos_local` | 6 Go, 250 % | +54 (HTTPS), +64 (second service HTTPS) | +53, `svc:dentalos` |
| Sanad | `sanad_app` | 2 Go, 100 % | aucun | +53, `svc:sanad` |
| Personnalisée | `<identifiant>` | 2 Go, 100 % | au choix | au choix |

Les conventions de DentalOS Local ne sont pas imposées aux autres profils.

## Sans menu

```sh
sudo cp /opt/dentalos-server-setup/current/examples/apps.d/temoin.conf /etc/dentalos-server/apps.d/monapp.conf
sudo nano /etc/dentalos-server/apps.d/monapp.conf             # schéma : configuration.md § application
sudo dentalos-server-setup --dry-run app add /etc/dentalos-server/apps.d/monapp.conf
sudo dentalos-server-setup app add /etc/dentalos-server/apps.d/monapp.conf
```

## Ensuite

```sh
sudo dentalos-server-setup app handoff <id>     # paramètres et commandes pour l'installateur de l'application
sudo dentalos-server-setup app list             # inventaire : comptes, plages, ports, sous-réseaux, services
sudo dentalos-server-setup access-sheet <id>    # fiche d'accès client (imprimable, sans secret)
```

Règles : un compte existant hors du registre n'est jamais repris (choisir un autre nom) ; ajouter un environnement
ne redémarre ni ne modifie les autres ; relancer `app add` conserve les réservations ; la désinstallation n'est
jamais automatique (`app uninstall-plan <id>` affiche le plan, les sauvegardes sont conservées).
