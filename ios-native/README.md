# MG EHS Tracker — application iOS native (Swift / SwiftUI)

Conversion de la web app « MG EHS » (MG EHS PHEV 2021, batterie 16,6 kWh, chargeur 3,7 kW). Aucun WKWebView.
iOS 17+, SwiftUI, Swift Charts, CoreLocation, données 100 % locales (JSON dans Application Support).

## Compiler l'IPA sans ouvrir Xcode
- **GitHub Actions** : pousse ce dossier à la racine d'un dépôt → onglet *Actions* → *Build IPA (non signé)* → artefact `MG_EHS_Tracker-ipa`.
- **En local (Mac)** : `./scripts/build_ipa.sh` → `MG_EHS_Tracker.ipa`.
- Installe l'IPA via SideStore, AltStore ou Sideloadly (ils le signent avec ton identifiant Apple).

## Structure
`MG_EHS_Tracker/` : `MGEHSApp` (TabView) · `HomeView` · `BatteryView` · `ConsoView` · `MaintenanceView` · `VehicleView` · `ReadingForm` · `Components` · `AppStore` (état + persistance) · `BatteryEstimator` (moteur de calcul) · `LocationService` (GPS) · `Maintenance*` · `WebImport` (import de la sauvegarde JSON de la web app).
`scripts/gen_pbxproj.py` régénère le projet Xcode après l'ajout d'un fichier ; `project.yml` = alternative XcodeGen.

## Importer tes données
Web app → Réglages → Sauvegarde → exporter le fichier ; dans l'app : onglet *Plus* → *Importer une sauvegarde de la web app*.
