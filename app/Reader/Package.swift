// swift-tools-version: 6.2
import PackageDescription

// Reader is a SwiftUI macOS app built with SwiftPM instead of Xcode.
//
// The app's code is one library target, ReaderKit, so that the iOS app can
// build from the same module. The `Reader` executable is a one-line entry
// point (ReaderMac/main.swift) that starts it.
//
// SwiftPM only produces a bare executable — it has no notion of an .app bundle,
// an Info.plist, or an asset catalog. `make app` (dpcommon-macapp) wraps the binary
// produced here into build/Reader.app. See BUILDING.md.
//
// The settings below mirror the build settings the old .xcodeproj carried, so
// the source compiles identically:
//   SWIFT_VERSION                  = 5.0  -> swiftLanguageMode(.v5)
//   SWIFT_DEFAULT_ACTOR_ISOLATION  = MainActor -> defaultIsolation(MainActor.self)
//   SWIFT_APPROACHABLE_CONCURRENCY = YES  -> the upcoming features listed below
//   SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES
let appSwiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v5),
    .defaultIsolation(MainActor.self),
    // SWIFT_APPROACHABLE_CONCURRENCY expands to this feature set.
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("DisableOutwardActorInference"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "Reader",
    platforms: [.macOS("15.7"), .iOS("26.0")],
    products: [
        .executable(name: "Reader", targets: ["Reader"]),
        // Named so Xcode offers a ReaderKit scheme and the iOS app can link it.
        .library(name: "ReaderKit", targets: ["ReaderKit"]),
    ],
    dependencies: [
        // DPUI: the UI tokens shared with Composer (spacing, status tones,
        // list density, theme palettes, text scale steps).
        .package(url: "https://github.com/tcarmody/datapoints-common", from: "0.8.5"),
    ],
    targets: [
        .target(
            name: "ReaderKit",
            dependencies: [.product(name: "DPUI", package: "datapoints-common")],
            path: "Reader",
            // Compiling an asset catalog needs actool, which ships only inside
            // Xcode. dpcommon-macapp renders AppIcon to an .icns with iconutil
            // instead, so the catalog is not a build input here.
            exclude: ["Assets.xcassets"],
            swiftSettings: appSwiftSettings
        ),
        .executableTarget(
            name: "Reader",
            dependencies: ["ReaderKit"],
            path: "ReaderMac",
            swiftSettings: appSwiftSettings
        ),
        .testTarget(
            name: "ReaderTests",
            dependencies: ["ReaderKit", .product(name: "DPUI", package: "datapoints-common")],
            path: "ReaderTests"
        )
    ]
)
