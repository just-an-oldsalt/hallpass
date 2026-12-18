// swift-tools-version: 6.0
//
// HallpassCore is shared logic that does not need NetworkExtension:
// the list parser, the compiled matcher, the DNS wire codec and the policy
// model. Keeping it in a plain package means `swift test` runs it on any Mac,
// with no signing identity and no system extension installed.
import PackageDescription

let package = Package(
    name: "Hallpass",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "HallpassCore", targets: ["HallpassCore"]),
    ],
    targets: [
        .target(name: "HallpassCore"),
        .testTarget(name: "HallpassCoreTests", dependencies: ["HallpassCore"]),
    ]
)
