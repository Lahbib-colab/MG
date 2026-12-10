#!/usr/bin/env bash
# Compile MG_EHS_Tracker et exporte un .ipa NON signé (SideStore, AltStore, Sideloadly).
# Prérequis : macOS + Xcode (outils en ligne de commande). Aucune interface Xcode n'est nécessaire.
set -euo pipefail

cd "$(dirname "$0")/.."
APP="MG_EHS_Tracker"
OUT="build"
rm -rf "$OUT" Payload "$APP.ipa"

# Régénère le projet si un fichier Swift a été ajouté (python3 est présent sur macOS/Xcode).
if command -v python3 >/dev/null 2>&1; then python3 scripts/gen_pbxproj.py; fi

xcodebuild \
  -project "$APP.xcodeproj" \
  -scheme "$APP" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$OUT" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  clean build

APP_PATH="$OUT/Build/Products/Release-iphoneos/$APP.app"
[ -d "$APP_PATH" ] || { echo "❌ $APP_PATH introuvable"; exit 1; }

mkdir Payload
cp -R "$APP_PATH" Payload/
zip -qry "$APP.ipa" Payload
rm -rf Payload
echo "✅ $APP.ipa créé ($(du -h "$APP.ipa" | cut -f1))"
