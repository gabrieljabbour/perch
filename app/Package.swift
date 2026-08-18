 // swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Perch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Perch",
            path: "Sources/Perch",
            resources: [.process("Resources")]
        ),
        .testTarget(name: "PerchTests", dependencies: ["Perch"], path: "Tests/PerchTests")
    ]
)
