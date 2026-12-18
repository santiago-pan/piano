// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Piano",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "PianoDSP",
            cSettings: [.unsafeFlags(["-O3", "-ffast-math"])]
        ),
        .executableTarget(
            name: "Piano",
            dependencies: ["PianoDSP"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
