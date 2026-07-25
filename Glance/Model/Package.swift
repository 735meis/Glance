// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GlanceModel",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GlanceModel", targets: ["GlanceModel"])
    ],
    dependencies: [
        .package(path: "../Engine"),
        .package(path: "Vendor/LiteRT-LM")
    ],
    targets: [
        .target(
            name: "GlanceModel",
            dependencies: [
                .product(name: "GlanceEngine", package: "Engine"),
                .product(name: "LiteRTLM", package: "LiteRT-LM")
            ],
            path: "Sources/GlanceModel"
        ),
        .testTarget(
            name: "GlanceModelTests",
            dependencies: ["GlanceModel"],
            path: "Tests/GlanceModelTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
