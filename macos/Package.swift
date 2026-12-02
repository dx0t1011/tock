// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tock",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Tock", path: "Sources/Tock")
    ]
)
