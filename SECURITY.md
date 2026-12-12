# Politique de sécurité

## Versions prises en charge

| Version | Correctifs de sécurité |
|---|---|
| dernière version publiée (y compris release candidate) | oui |
| versions antérieures | non : mettre à jour ([docs/mise-a-jour.md](docs/mise-a-jour.md)) |

## Signaler une vulnérabilité

**Ne pas ouvrir de ticket public.** Utiliser le signalement privé de GitHub : onglet *Security* du dépôt →
*Report a vulnerability* (« Private vulnerability reporting »). Indiquer la version, le scénario et l'impact ;
ne joindre aucune donnée réelle de patient, aucun mot de passe, aucune clé.

Accusé de réception visé sous 5 jours ouvrés ; correctif ou mesure de contournement annoncé dans le `CHANGELOG.md`
de la version corrective, avec crédit au rapporteur s'il le souhaite.

## Authenticité des versions

Chaque release publie `SHA256SUMS` et sa signature OpenSSH `SHA256SUMS.sig`. La clé publique figure dans
`keys/allowed_signers` ; son empreinte est aussi publiée par un canal indépendant ([docs/installation.md](docs/installation.md)).
Une archive dont la signature ou l'empreinte ne se vérifie pas ne doit pas être utilisée.

Clés révoquées : aucune.

## Périmètre

Server Setup s'exécute en root et modifie la configuration système (comptes, SSH, pare-feu, systemd, stockage).
Sont notamment dans le périmètre : élévation de privilèges, contournement de l'isolation entre environnements
applicatifs, perte d'accès distant non rattrapée par le retour arrière, fuite d'un secret dans un fichier, un
journal ou un rapport, injection via la configuration.
