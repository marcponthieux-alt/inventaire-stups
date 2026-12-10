# Inventaire stupéfiants · AliceInventaireStup

Application d'inventaire des stupéfiants pour l'officine :

- **Smartphones Android** : inventaire hors ligne (photo de la feuille A4, scan DataMatrix, saisie boîtes + unités, code couleur rouge/vert, commentaire, résumé WhatsApp).
- **PC Windows** : petit serveur local qui centralise les inventaires et une page de consultation (historique avec recherche par date, topos de fin d'inventaire, écarts en cours, faibles rotations, références, collaborateurs).

Aucune donnée ne quitte l'officine : les téléphones envoient leurs inventaires au PC par le Wi-Fi local. Les collaborateurs sont enregistrés sous la forme « Prénom + 2 lettres du nom ».

## Téléchargement

Dernière version : onglet **Releases** du dépôt (`InventaireStups.apk` et `InventaireStups-Serveur.exe`).

## Installation du PC (une seule fois)

1. Créez un dossier, par exemple `C:\InventaireStups`, et placez-y `InventaireStups-Serveur.exe`.
2. Double-cliquez dessus. Une fenêtre noire s'ouvre avec l'**adresse à saisir dans les téléphones**, et la page de consultation s'ouvre dans le navigateur.
   - Windows SmartScreen peut afficher « Windows a protégé votre ordinateur » : cliquez **Informations complémentaires → Exécuter quand même**.
   - Si le pare-feu demande une autorisation : cochez **Réseaux privés** et validez.
3. Laissez cette fenêtre ouverte pendant la journée. Pour un démarrage automatique : placez un raccourci de l'exe dans le dossier `shell:startup` (Win+R → `shell:startup`).
4. Les données sont dans le sous-dossier `donnees\` (base + sauvegarde quotidienne automatique, 60 jours conservés). Si ce dossier n'est pas modifiable (programme placé dans « Program Files »), elles vont dans `%LOCALAPPDATA%\AliceInventaireStup\donnees`.

Conseil : donnez au PC une **adresse IP fixe** sur la box/le routeur, sinon l'adresse peut changer et il faudra la ressaisir dans les téléphones.

## Installation des smartphones Android

1. Sur le téléphone, ouvrez la page Releases et téléchargez `InventaireStups.apk`.
2. Ouvrez le fichier ; autorisez « l'installation d'applications inconnues » pour le navigateur si Android le demande.
3. Dans l'application : **Réglages (roue dentée) → Scanner le QR code du PC** (page de consultation du PC, onglet Réglages).
4. Choisissez le collaborateur du jour sur l'écran d'accueil.

Les mises à jour s'installent par-dessus la version précédente sans perte de données.

## Références

Les 82 références du dépôt STUP (liste LGO du 01/12/2026) sont préchargées avec leur nombre d'unités par boîte (onglet Références du PC).
Pour charger la liste complète : fichier CSV `CIP;Dénomination;Unités par boîte;Forme` à importer depuis l'onglet Références.

## Mots-clés WhatsApp

`#INV_RECEPTION`, `#INV_ROTATION`, `#INV_ECART` (type d'inventaire) · `#CONFORME`, `#ECART`, `#SANSTHEO`, `#NONINVENTORIE` (résultat).

## Développement

- `app/` : application Flutter (Android). Le projet Android est généré à la compilation (`flutter create`) puis complété par `app/tool/patch_android.py`.
- `server/` : serveur Python (bibliothèque standard + `segno` pour le QR code).
- `.github/workflows/build.yml` : compilation automatique de l'APK et de l'EXE à chaque modification, publiés dans Releases.
- La signature Android stable provient du secret `ANDROID_KEYSTORE_B64`.

## Export vers le LGO (LGPI)

Onglet **Export LGO** du PC → « Générer le fichier d'import LGO » (comptages du jour même et de moins de 12 h ; écarts sur confirmation).
Fichier `.txt` à positions fixes, conforme au format « AliceInventaireStup » déclaré dans LGPI (Saisie de l'inventaire › Format(s) du fichier à importer) :

| Zone | Position | Taille |
|---|---|---|
| Code 1 (CIP13) | 1 | 13 |
| Quantité (unités) | 15 | 5 |
| Désignation | 22 | 40 |

La date de génération du fichier devient la date de mise à jour LGO des références exportées.

## Version optique (sans réseau)

Deuxième version, installable à côté de la version réseau : `InventaireStups-Optique.apk` + `InventaireStups-Serveur-Optique.exe`.

- Le programme PC n'écoute que le PC lui-même (`http://localhost:8766`) : aucun accès réseau, aucun réglage de pare-feu.
- **PC → téléphone** : onglet « Échange optique », bouton « Stupéfiants réceptionnés » ou « Inventaire » ; le PC affiche le(s) QR code(s) des stocks (PDF du LGO de moins de 30 min), le téléphone les lit avec sa caméra.
- **Téléphone → PC** : en fin d'inventaire, « Transférer au PC » ; le téléphone affiche un ou plusieurs DataMatrix (défilement automatique), lus à la douchette dans le champ de l'onglet « Échange optique ». Ordre libre, doublons ignorés, code erroné refusé (clé de contrôle).
- Les codes ne contiennent que des chiffres (fiable avec une douchette en mode clavier). Les photos de bons de livraison restent sur le téléphone.

## v1.7

- **PDF « Liste des produits pour l'inventaire »** (LGPI) : lu comme le PDF « Inventaire » (stocks seuls, sans liste). Le stock total en unités est la dernière colonne ; tout le dépôt y figure, les produits à 0 hors liste sont ignorés. Validé sur le PDF du 08/12/2026 : 148 produits, 5 631 unités (= sous-total imprimé). Validité de 30 min à partir de l'heure imprimée dans le PDF.
- **Plusieurs photos de bons de livraison** par réception (1 à 2 par commande en général) : après chaque photo, le téléphone propose d'en prendre une autre.
- **WhatsApp** : en fin d'inventaire, les photos des bons sont jointes au message (texte + photos via la liste de partage ; si le texte dépasse ~950 caractères, texte puis photos en deux envois).

## v1.8

- **Codes pour LGPI (téléphone)** : en fin d'inventaire, le téléphone affiche des DataMatrix à scanner avec la douchette dans la saisie libre de l'inventaire LGPI. Format : `CIP ⏎ quantité en unités ⏎⏎⏎` pour chaque référence, **10 références par code**. Seules les références **conformes** sont codées ; écarts et « sans théorique » sont listés en bas de l'écran, à saisir à la main.
- **Réglage douchette Honeywell 3320g** (obligatoire) : pause de 0,3 s après le caractère Entrée (`DLYCRX60.` puis `DLY_XX0D.`) — il faut que le réglage soit bien enregistré (vérifié sur site).
- **Version optique, PC** : seule la transmission des stocks LGO → téléphone reste visible (« Stocks LGO → téléphone », « Inventaire PDF LGO », « Références »). Le reste est masqué derrière « Autres fonctions » (non supprimé).
- **Version optique, téléphone** : la transmission des inventaires vers le PC est désactivée par défaut (Réglages › « Transmettre aussi les inventaires au PC »).

## v1.9

- **Accueil du téléphone** : le choix de « collaborateur du jour » est remplacé par le bouton « Charger les stocks théoriques avant inventaire » (QR du PC). Les stocks chargés servent à **plusieurs inventaires à la suite** tant que le PDF a **30 min au plus** (ancienneté affichée en direct).
- **Opérateur** : identifié à **chaque nouvel inventaire**.
- **Message WhatsApp** : bilan sur 2 lignes (écarts, conformes), écarts d'abord, 2 lignes vides, puis les conformes avec seulement ✅.
