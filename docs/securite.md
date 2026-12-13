# Sécurité et isolation

## Comptes

| Compte | Droits | Accès |
|---|---|---|
| administrateur (`dentalos-admin`) | sudo | clé SSH individuelle ; mot de passe de **console** (secours local, saisi masqué, remis sous pli) |
| technicien `admin` | sudo | sa propre clé |
| technicien `tech` | aucun sudo, sauf `dentalos-server-check`, `audit`, `app list` (`/etc/sudoers.d/dentalos-server-setup`, validé par `visudo -c`) | sa propre clé |
| compte d'application | **aucun** sudo, hors `docker`/`sudo`/`adm`/`lxd`, mot de passe verrouillé, dossier 700 | clé du technicien pour ce compte (`no-agent-forwarding,no-X11-forwarding`, `from=` possible) ; obligatoire pour DentalOS Local, dont l'installateur se lance en session SSH **directe** du compte (jamais `sudo -iu` / `su`) |

Aucun mot de passe universel ; aucune clé commune (contrôle : une clé présente sur plusieurs comptes = avertissement) ;
aucune clé privée dans le dépôt, les scripts ou les supports (refus explicite d'un fichier contenant `PRIVATE KEY`).

## Isolation entre applications

Compte, UID/GID, plages subuid/subgid disjointes (65 536, après toutes les plages existantes, alignées), démon
Docker rootless et socket propres (`/run/user/<uid>/docker.sock`, 660 au compte), images, conteneurs, volumes,
réseaux, pool d'adresses, bloc de ports, préfixe de sous-réseau, secrets, sauvegardes (dossier 700), services
systemd utilisateur, plafonds `MemoryMax` / `CPUQuota` / `TasksMax` sur `user-<uid>.slice`.
Aucune commande Docker n'est lancée sans compte et socket explicites.

## SSH (étape 08)

`/etc/ssh/sshd_config.d/00-dentalos-server-setup.conf` : clés seulement (si l'administrateur a une clé valide),
`PermitRootLogin no`, `MaxAuthTries 4`, `LoginGraceTime 30`, `X11Forwarding no`, `LogLevel VERBOSE` (empreinte de
la clé de chaque connexion dans le journal), `RevokedKeys /etc/ssh/dentalos-revoked-keys`. Pas d'`AllowUsers`
(il exclurait les comptes d'autres applications). fail2ban : 5 échecs / 10 min → 1 h.

Révocation : `sudo dentalos-server-setup ssh revoke <clé.pub | SHA256:…>` → clé retirée de tous les comptes (copies
gardées) **et** ajoutée à `RevokedKeys` (refusée partout). Inventaire : `ssh list` (empreintes seulement).

Anti-verrouillage : `sshd -t`, `sshd -T -C user=<admin>` (l'administrateur garde l'accès par clé), rechargement
sans couper les sessions, retour arrière automatique à 10 min sauf `ssh confirm` après une **nouvelle** connexion.

## Secrets

Jamais en argument de processus, en journal, en rapport ou dans un fichier de configuration. Saisie masquée
(`read -s`) ; mot de passe transmis à `chpasswd` par l'entrée standard ; clé Tailscale par fichier 600 sur tmpfs,
`--auth-key=file:`, effacé ensuite. Le diagnostic ne lit aucun `.env`, aucune clé (empreintes seulement).
Contrôles statiques dans les tests : pas de secret en argument, pas de commande interdite
(`ufw reset`, `serve reset`, `prune`, `reboot`, `dist-upgrade`, `AllowUsers`).
