# Rapport de compatibilité matérielle

Contrôlé par l'étape 01 (lecture seule, avant toute modification). Un prérequis **bloquant** arrête la
préparation (NOT READY, rien modifié) ; une **recommandation** non satisfaite donne READY WITH WARNINGS.
Un serveur n'est jamais déclaré incompatible parce qu'il diffère de la configuration commerciale de référence.
Aucune configuration matérielle n'est imposée, y compris pour DentalOS Local chez un cabinet (décision de l'éditeur du
20/12/2026) : les prérequis bloquants ci-dessous sont les seules exigences, avec le disque externe de sauvegarde
dédié pour DentalOS Local (étape 11) ; la colonne « Recommandé » reste une recommandation (manuel du technicien, A.1).
Sans AVX2, Cephalus IA est plus lent et n'est pas qualifié ; le cœur clinique n'est pas concerné.

| Élément | Bloquant | Recommandé (référence commerciale) | Justification |
|---|---|---|---|
| Architecture | x86_64 | — | images DentalOS épinglées amd64 |
| Instructions CPU | x86-64-v2 : SSE4.1, SSE4.2, SSSE3, POPCNT, CX16 | AVX, AVX2, FMA | Cephalus : NumPy 2 (base x86-64-v2), onnxruntime 1.31 (AVX2 = inférence rapide) |
| Processeur | ≥ 2 cœurs logiques | ≥ 4 (Intel Core i5 ou équivalent) | constructions d'images, Supabase |
| Mémoire (visible par le noyau) | ≥ 3,5 Gio (machine « 4 Go ») | 16 Go ; Σ plafonds des applications + 2 Gio ≤ mémoire | une instance DentalOS est plafonnée à 6 Gio |
| Système `/` | ≥ 5 Gio libres | ≥ 10 Gio libres | paquets, journaux (aucune donnée applicative) |
| Données des applications (système de fichiers de `/home` + espace libre de son groupe LVM) | ≥ 40 Gio | ≥ 100 Gio | images et volumes Docker rootless, instantanés U6 de l'Updater (volumes Docker), données, modèles IA, sauvegardes locales : tout est sous le dossier du compte |
| Disque interne (physique, `lsblk`) | — | SSD (non rotatif), ≥ 400 Go (référence 512 Go) | |
| SMART | état « FAILED » = échec (niveau recommandé, à traiter avant livraison) | PASSED | |
| Disque externe | — | SSD USB 1 To | sauvegardes 90 jours |
| Réseau | une interface physique | Ethernet Gigabit | |
| Démarrage | — | UEFI | |
| Système | Ubuntu 24.04 LTS | — | seule version validée en V1 |
| Noyau | cgroup v2, espaces de noms utilisateur, nf_tables | overlayfs | Docker rootless, plafonds par application |
| Températures | — | < 80 °C | |

Liste de contrôle manuelle (`dentalos-server-setup checklist`) : BIOS « Restore on AC Power Loss = Power On »,
VT-x, mot de passe BIOS, ordre de démarrage, onduleur (autonomie, serveur et box branchés), test de coupure réelle
en fenêtre autorisée, SSD externe étiqueté, réservation DHCP, ventilation.

Mesures du laboratoire de recette : voir [`recette.md`](recette.md).
