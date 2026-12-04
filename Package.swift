// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AIBalance",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AIBalance", targets: ["AIBalance"])
    ],
    targets: [
        .executableTarget(
            name: "AIBalance",
            path: "Sources/AIBalance",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
