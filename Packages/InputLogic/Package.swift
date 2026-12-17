// swift-tools-version: 6.0

import PackageDescription

// Linux tests for the app sources that do not need Apple frameworks (scripts/test-ios.sh).
// Sources/InputLogic holds symlinks into OpenParsec/; the app itself does not use this package.
let package = Package(
    name: "InputLogic",
    targets: [
        .target(name: "InputLogic", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "CHEVCSlices"),
        .testTarget(name: "InputLogicTests", dependencies: ["InputLogic", "CHEVCSlices"]),
    ]
)
