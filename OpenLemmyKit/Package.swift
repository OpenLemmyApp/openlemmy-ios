// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenLemmyKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "OpenLemmyKit", targets: ["OpenLemmyKit"]),
        .library(name: "OpenLemmyTor", targets: ["OpenLemmyTor"]),
    ],
    targets: [
        .target(name: "OpenLemmyKit"),
        // Tor, OpenSSL and libevent, built from signed sources by scripts/tor/build-tor.sh.
        // Not kept in git: run that script once after cloning. See docs/TOR.md.
        .binaryTarget(name: "CTor", path: "Vendor/CTor.xcframework"),
        .target(name: "OpenLemmyTor", dependencies: ["CTor"], linkerSettings: [.linkedLibrary("z")]),
        .testTarget(
            name: "OpenLemmyKitTests",
            dependencies: ["OpenLemmyKit", "OpenLemmyTor"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
