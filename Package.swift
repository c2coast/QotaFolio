// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "QotaFolioCore",
    platforms: [.macOS(.v26)],
    products: [
        // The files this app writes, and the types they decode into. Linked on its own by
        // anything that only reads them: the `qota` command.
        .library(name: "QotaFolioModel", targets: ["QotaFolioModel"]),
        .library(name: "QotaFolioCore", targets: ["QotaFolioCore"]),
        .library(name: "QotaFolioCoreXcode", type: .dynamic, targets: ["QotaFolioCore"]),
    ],
    targets: [
        .target(
            name: "QotaFolioModel",
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .target(
            name: "QotaFolioCore",
            dependencies: ["QotaFolioModel"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
