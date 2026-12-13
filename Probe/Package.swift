// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PuffPuffRawProbe",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "PuffPuff", path: ".."),
        .package(
            url: "https://github.com/Kyome22/OpenMultitouchSupport.git",
            exact: "4.0.0"
        ),
    ],
    targets: [
        .executableTarget(
            name: "PuffPuffRawProbe",
            dependencies: [
                .product(name: "PuffPuffApp", package: "PuffPuff"),
                .product(name: "PuffPuffInteraction", package: "PuffPuff"),
                .product(name: "OpenMultitouchSupport", package: "OpenMultitouchSupport"),
            ]
        )
    ]
)
