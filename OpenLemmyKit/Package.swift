// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenLemmyKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "OpenLemmyKit", targets: ["OpenLemmyKit"]),
    ],
    targets: [
        .target(name: "OpenLemmyKit"),
        .testTarget(
            name: "OpenLemmyKitTests",
            dependencies: ["OpenLemmyKit"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
