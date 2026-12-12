# Mettre à jour Server Setup

Mettre à jour l'**outil** ne modifie **aucun environnement applicatif** : ni compte, ni démon Docker, ni conteneur,
ni registre, ni sauvegarde. Les versions sont installées côte à côte ; on peut revenir à la précédente.

1. Lire le `CHANGELOG.md` de la nouvelle version (changements de comportement, de configuration).
2. Télécharger et vérifier la nouvelle version : [installation.md](installation.md) §§ 1 à 3.
3. Installer à côté de l'ancienne :

```sh
cd ~/dentalos-server-setup/dentalos-server-setup-<nouvelle version>
sudo bin/dentalos-server-setup verify
sudo bin/dentalos-server-setup self-install     # /opt/dentalos-server-setup/<nouvelle>, lien « current » basculé
ls /opt/dentalos-server-setup/                  # l'ancienne version reste présente
```

4. Contrôler, **sans rien modifier** : `sudo dentalos-server-check`.
5. Réappliquer une étape seulement si le `CHANGELOG.md` le demande (`sudo dentalos-server-setup step NN`, après
   `--dry-run`). Les étapes sont idempotentes : rien n'est dupliqué ni recréé.

Revenir à la version précédente :

```sh
sudo ln -sfn /opt/dentalos-server-setup/<ancienne version> /opt/dentalos-server-setup/current
dentalos-server-setup version
```

Le schéma de configuration (`DSS_CONFIG_VERSION=1`) ne change pas au sein de la version majeure 1 ; un changement
incompatible porterait la version 2, annoncée dans le `CHANGELOG.md`.
