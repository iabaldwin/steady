// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "SteadyCore", platforms: [.macOS(.v13)], products: [.library(name: "SteadyCore", targets: ["SteadyCore"])], targets: [
    .target(name: "SteadyCore", path: "Steady/Core"),
    .testTarget(name: "SteadyCoreTests", dependencies: ["SteadyCore"], path: "Tests")
])
