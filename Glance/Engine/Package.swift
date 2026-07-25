// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GlanceEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GlanceEngine", targets: ["GlanceEngine"])
    ],
    targets: [
        .target(name: "GlanceEngine", path: "Sources/GlanceEngine")
    ]
)
