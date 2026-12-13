// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PuffPuff",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "PuffPuff", targets: ["PuffPuff"]),
        .library(name: "PuffPuffApp", targets: ["PuffPuffApp"]),
        .library(name: "PuffPuffInteraction", targets: ["PuffPuffInteraction"]),
    ],
    targets: [
        .executableTarget(name: "PuffPuff", dependencies: ["PuffPuffApp"]),
        .target(name: "PuffPuffApp", dependencies: ["PuffPuffInteraction"]),
        .target(name: "PuffPuffInteraction"),
        .testTarget(name: "PuffPuffInteractionTests", dependencies: ["PuffPuffInteraction"]),
        .testTarget(name: "PuffPuffAppTests", dependencies: ["PuffPuffApp", "PuffPuffInteraction"]),
    ]
)
