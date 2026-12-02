// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tg2otoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Tg2otoCore", targets: ["Tg2otoCore"]),
        .executable(name: "tg2oto-cli", targets: ["tg2oto-cli"]),
    ],
    targets: [
        .target(name: "Tg2otoCore"),
        .executableTarget(name: "tg2oto-cli", dependencies: ["Tg2otoCore"]),
    ]
)
