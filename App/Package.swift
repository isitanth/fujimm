// swift-tools-version:6.0
import PackageDescription

// The menu bar app lives in its own package on purpose. The CLI at the
// repository root promises that `swift build` builds fujimm and nothing else:
// no SwiftUI, no newer toolchain, no newer macOS. Nesting the app here keeps
// that promise; the root Package.swift does not know this one exists.
//
// Three targets:
//   GlassMenuKit   the reusable panel template (design only, no fujimm knowledge)
//   GlassMenuDemo  a replica of the macOS Tahoe Weather panel, to check fidelity
//   FujimmBar      the fujimm menu bar app, built from GlassMenuKit
//   FujimmBarTests the pure logic: decoding the CLI's JSON, and the values the
//                  panel derives from it. No window, no card, no subprocess.
let package = Package(
    name: "FujimmBar",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GlassMenuKit", targets: ["GlassMenuKit"]),
        .executable(name: "GlassMenuDemo", targets: ["GlassMenuDemo"]),
        .executable(name: "FujimmBar", targets: ["FujimmBar"]),
    ],
    targets: [
        .target(
            name: "GlassMenuKit",
            path: "Sources/GlassMenuKit"
        ),
        .executableTarget(
            name: "GlassMenuDemo",
            dependencies: ["GlassMenuKit"],
            path: "Sources/GlassMenuDemo"
        ),
        .executableTarget(
            name: "FujimmBar",
            dependencies: ["GlassMenuKit"],
            path: "Sources/FujimmBar"
        ),
        .testTarget(
            name: "FujimmBarTests",
            dependencies: ["FujimmBar"],
            path: "Tests/FujimmBarTests"
        ),
    ]
)
