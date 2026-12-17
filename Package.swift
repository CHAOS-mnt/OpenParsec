// swift-tools-version: 6.0

import PackageDescription

// App package for building without a Mac: xtool + the Darwin Swift SDK on Linux/WSL.
// Use scripts/build-ios.sh, which first runs scripts/prepare-ios.sh to generate the two inputs under
// .build/ios-scripts (Info.plist and ParsecSDK.xcframework). OpenParsec.xcodeproj is independent of this file.
let package = Package(
    name: "OpenParsec",
    platforms: [
        // Keep equal to IPHONEOS_DEPLOYMENT_TARGET in OpenParsec.xcodeproj.
        .iOS("15.0"),
    ],
    products: [
        // xtool expects exactly one library product: the app. Its name is the executable and .ipa name.
        .library(name: "OpenParsec", targets: ["OpenParsec"]),
    ],
    targets: [
        // The target name is also the Swift module name that Info.plist's scene delegate class refers to.
        .target(
            name: "OpenParsec",
            dependencies: ["COpenParsecAudio", "ParsecSDK"],
            path: "OpenParsec",
            exclude: [
                "Assets.xcassets",  // copied as plain files by xtool.yml, read by SwiftPM/AssetCatalog.swift
                "Base.lproj",       // needs ibtool; Info.plist uses UILaunchScreen instead
                "Info.plist",
                "OpenParsec-Bridging-Header.h",
                "Preview Content",
                "audio.c",          // compiled by COpenParsecAudio, like ParsecHEVCPatch.c
                "audio.h",
                "HEVCSlices.h",
                "ParsecHEVCPatch.c",
                "ParsecHEVCPatch.h",
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
                // Same bridging header as the Xcode target, so the sources need no extra import.
                .unsafeFlags([
                    "-import-objc-header",
                    "\(Context.packageDirectory)/OpenParsec/OpenParsec-Bridging-Header.h",
                    "-Xcc", "-DGLES_SILENCE_DEPRECATION",  // as in the Xcode build settings
                ]),
            ],
            linkerSettings: [
                // The Linux link stamps the deployment target as the SDK version, and iOS then runs the app in
                // compatibility mode for that old release. The last -platform_version wins. Keep the first number
                // equal to `platforms` and the second to the Darwin SDK version; build-ios.sh checks the result.
                .unsafeFlags([
                    "-Xlinker", "-platform_version",
                    "-Xlinker", "ios", "-Xlinker", "15.0", "-Xlinker", "27.1",
                ]),
                // Keeps SceneDelegate, see SwiftPM/SceneDelegateAnchor.swift.
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_openparsec_scene_delegate_class"]),
            ]
        ),
        // SwiftPM does not allow C and Swift in one target; this one includes OpenParsec/*.c.
        .target(
            name: "COpenParsecAudio",
            path: "SwiftPM/COpenParsecAudio",
            linkerSettings: [.linkedFramework("AudioToolbox"), .linkedFramework("CoreMedia"), .linkedFramework("VideoToolbox")]
        ),
        // Frameworks/ParsecSDK.framework wrapped as an .xcframework, the only form SwiftPM accepts.
        .binaryTarget(name: "ParsecSDK", path: ".build/ios-scripts/ParsecSDK.xcframework"),
    ]
)
