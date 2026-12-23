// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "UpdateQ",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "UpdateQ",
            path: "Sources/UpdateQ",
            resources: [.copy("recipes.json")]
        )
    ]
)
