// swift-tools-version:5.9
// Tests du calcul de prévision et de la détection des trajets : `cd ios-native/ForecastTests && swift test`
// Les sources sont des liens vers les fichiers de l'app : c'est bien le code livré qui est testé.
import PackageDescription

let package = Package(
    name: "ForecastTests",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ForecastCore"),
        .testTarget(name: "ForecastCoreTests", dependencies: ["ForecastCore"]),
    ]
)
