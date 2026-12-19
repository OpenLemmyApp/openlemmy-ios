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
        // obfs4 and Snowflake (the Tor Project's lyrebird), built by scripts/tor/build-bridges.sh.
        .binaryTarget(name: "CPT", path: "Vendor/CPT.xcframework"),
        .target(name: "OpenLemmyTor", dependencies: ["CTor", "CPT"], linkerSettings: [
            .linkedLibrary("z"), .linkedLibrary("resolv"),
            .linkedFramework("CoreFoundation"), .linkedFramework("Security"),
        ]),
        .testTarget(
            name: "OpenLemmyKitTests",
            dependencies: ["OpenLemmyKit", "OpenLemmyTor"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
