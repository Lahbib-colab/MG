# MG EHS – Carnet de bord (application installable) · version 6.35.0

## Fichiers (tous à la racine, au même niveau)
- `index.html` : l'application
- `manifest.webmanifest`, `sw.js` : installation sur l'écran d'accueil et mode hors ligne
- `icon-192.png`, `icon-512.png`, `apple-touch-icon.png`, `favicon.png` : icônes

## Publier avec GitHub Pages
1. Crée un dépôt (par exemple `MG-EHS`) et envoie tous les fichiers à la racine.
2. Dépôt > Settings > Pages > Source : branche `main`, dossier `/ (root)`.
3. Ouvre l'adresse `https://TON-PSEUDO.github.io/MG-EHS/` sur ton iPhone, dans Safari.

## Installer sur l'iPhone
Safari > bouton Partager > « Sur l'écran d'accueil ». L'app s'ouvre en plein écran, sans barre d'adresse.

## À savoir
- Les données restent sur l'appareil (stockage local). Fais une sauvegarde dans Réglages > Données avant de changer d'adresse ou d'appareil : chaque adresse a ses propres données.
- Le HTTPS est requis pour la localisation et le mode hors ligne (GitHub Pages le fournit).
- Pour publier une mise à jour, remplace `index.html` et change `mg-ehs-v68` en `mg-ehs-v68` dans `sw.js`.

## Wallet : export vers Apple Wallet
- `Exporter · Apple Wallet` (dans le Wallet de l'app) propose l'**image PNG** de la carte (Photos / Fichiers) ou une **archive de pass à signer**.
- Apple n'ajoute dans Wallet que des passes `.pkpass` **signés** avec un certificat « Pass Type ID » de ton compte Apple Developer. Le script `scripts/sign-pkpass.sh` (openssl, zip, python3, curl) crée manifest + signature + `.pkpass` ; la procédure est aussi dans le `LISEZ-MOI.txt` de l'archive exportée.
- Les scans de documents ne sont jamais inclus dans le pass ; le numéro est masqué sauf si tu l'actives.

## Lecture des factures (100 % locale)
- **PDF avec texte** : lus directement par l'app (lecteur PDF embarqué + lecture directe en secours). Rien à installer.
- **Photos et PDF scannés** : nécessitent le moteur de lecture optique, à installer une seule fois :
  1. `bash scripts/fetch-ocr-assets.sh` (Node.js requis) crée `vendor/tesseract/` (≈ 10 Mo : moteur + français).
  2. Publie le dossier `vendor/` avec le reste. Le service worker le garde en cache : ensuite, plus aucun réseau n'est nécessaire.
  3. Sans ce dossier, l'app essaie le réseau, puis propose « Texte en direct » de l'iPhone ou la saisie guidée.
- Conseil de prise de vue : document à plat, lumière uniforme, texte net et plein cadre. L'app corrige les ombres et redresse l'image.
