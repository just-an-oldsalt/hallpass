// swift-tools-version: 6.0
// The scale benchmark behind docs/performance.md. Run it with `make bench`.
import PackageDescription
let package = Package(
    name: "bench", platforms: [.macOS(.v15)],
    dependencies: [.package(name: "Hallpass", path: "..")],
    targets: [.executableTarget(name: "bench", dependencies: [.product(name: "HallpassCore", package: "Hallpass")],
                                swiftSettings: [.swiftLanguageMode(.v5)])]
)
