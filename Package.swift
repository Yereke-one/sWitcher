// swift-tools-version:5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "SwitcherCore", exclude: ["Resources"]),
    .executableTarget(name: "switcher-eval", dependencies: ["SwitcherCore"]),
    .executableTarget(name: "switcher-try", dependencies: ["SwitcherCore"]),
    .testTarget(name: "SwitcherCoreTests", dependencies: ["SwitcherCore"]),
]
#if os(macOS)
targets.append(.executableTarget(name: "sWitcher", dependencies: ["SwitcherCore"]))
#endif

let package = Package(
    name: "sWitcher",
    platforms: [.macOS(.v14)],
    products: [.library(name: "SwitcherCore", targets: ["SwitcherCore"])],
    targets: targets
)
