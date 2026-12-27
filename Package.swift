// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "NuboClean",
    platforms: [.macOS(.v14)],
    targets: [
        // Skanowanie, ochrona ścieżek i usuwanie. Bez interfejsu.
        .target(name: "CleanCore", swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]),
        .executableTarget(name: "NuboClean", dependencies: ["CleanCore"],
                          swiftSettings: [.unsafeFlags(["-Osize"], .when(configuration: .release))]),
        // Testy na sztucznych plikach i skan tylko do odczytu. Nie trafia do aplikacji.
        .executableTarget(name: "clean-tool", dependencies: ["CleanCore"]),
    ]
)
