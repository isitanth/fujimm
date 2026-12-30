// swift-tools-version:6.4
import PackageDescription

// The menu bar app lives in its own package on purpose. The CLI at the
// repository root promises that `swift build` builds fujimm and nothing else:
// no SwiftUI, no newer toolchain, no newer macOS. Nesting the app here keeps
// that promise; the root Package.swift does not know this one exists.
//
// macOS 27 and nothing older (docs/menubar-app.md, decision 8). The panel is
// opened and closed by the status item's expanded interface session, an API
// of that release, and one minimum means one code path: no compiler checks,
// no second look to keep and test.
//
// Targets:
//   GlassMenuKit   the reusable panel template (design only, no fujimm knowledge)
//   GlassMenuDemo  a replica of the macOS Weather panel, to check fidelity
//   FujimmBar      the fujimm menu bar app, built from GlassMenuKit
//   GlassMenuKitTests  the kit's arithmetic, where zones, tiles and the window
//                  go, and the order of the layers in a window off every screen
//   FujimmBarTests the pure logic: decoding the CLI's JSON, and the values the
//                  panel derives from it. No window, no card, and no fujimm
//                  but the one FUJIMM_PATH names (RealFujimmTests).
let package = Package(
    name: "FujimmBar",
    platforms: [.macOS(.v27)],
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
            name: "GlassMenuKitTests",
            dependencies: ["GlassMenuKit"],
            path: "Tests/GlassMenuKitTests"
        ),
        .testTarget(
            name: "FujimmBarTests",
            dependencies: ["FujimmBar"],
            path: "Tests/FujimmBarTests"
        ),
    ]
)
