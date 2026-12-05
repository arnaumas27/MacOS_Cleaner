// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Neteja",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Neteja", path: "Sources/Neteja")
    ]
)
