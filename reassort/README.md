# Réassort Tiroirs

Application Android (hors ligne) pour préparer le réassort des médicaments rangés dans les tiroirs de l'espace de vente.

- Listes importées depuis les fichiers `tiroir.csv` du LGO (CIP, désignation, dépôt) ; doublons supprimés : ROBOT si l'un des dépôts est ROBOT, sinon PHARMA.
- Quantité + / − par référence (défaut = maximum, à renseigner à la première utilisation), validation par ligne, réglages (dépôt, maximum, ordre, suppression).
- « Commander » : lignes ROBOT → QR codes de 10 références (CIP ⏎ quantité ⏎ CIP ⏎ quantité ⏎ …) ; lignes PHARMA → validation une par une ; lignes non validées → réassort en cours.
- Format du code : voir `app/lib/codes.dart` (`kEnter`, `kRefsPerCode`).

Compilation uniquement dans GitHub Actions ; l'APK est publié dans « Releases ». Aucun nom de pharmacie ni donnée personnelle dans le dépôt.
