// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BookkeepingCore",
    platforms: [.iOS("18.0"), .macOS(.v13)],
    products: [.library(name: "BookkeepingCore", targets: ["BookkeepingCore"])],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "BookkeepingCore", dependencies: ["CSQLite"]),
        .testTarget(name: "BookkeepingCoreTests", dependencies: ["BookkeepingCore", "CSQLite"])
    ]
)
