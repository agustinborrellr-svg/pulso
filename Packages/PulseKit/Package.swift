// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PulseKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "WhoopProtocol", targets: ["WhoopProtocol"]),
        .library(name: "PulseStore", targets: ["PulseStore"]),
        .library(name: "PulseAnalytics", targets: ["PulseAnalytics"]),
        .library(name: "PulseFeatures", targets: ["PulseFeatures"]),
        .library(name: "PulseIntegrations", targets: ["PulseIntegrations"]),
        .library(name: "PulseECG", targets: ["PulseECG"]),
        .library(name: "PulseIntelligence", targets: ["PulseIntelligence"]),
    ],
    targets: [
        // On Apple platforms SQLite3 ships with the SDK; on Linux (CI / tests) we link the system lib.
        .systemLibrary(name: "CSQLite", path: "Sources/CSQLite"),
        .target(name: "WhoopProtocol"),
        .target(
            name: "PulseStore",
            dependencies: [
                "WhoopProtocol",
                .target(name: "CSQLite", condition: .when(platforms: [.linux])),
            ]
        ),
        .target(name: "PulseAnalytics", dependencies: ["PulseStore", "WhoopProtocol"]),
        .target(name: "PulseFeatures", dependencies: ["PulseAnalytics", "PulseStore"]),
        .target(name: "PulseIntegrations", dependencies: ["PulseStore"]),
        .target(name: "PulseECG", dependencies: ["PulseStore", "WhoopProtocol"]),
        .target(name: "PulseIntelligence", dependencies: ["PulseAnalytics", "PulseStore"]),
        .testTarget(name: "WhoopProtocolTests", dependencies: ["WhoopProtocol"]),
        .testTarget(name: "PulseStoreTests", dependencies: ["PulseStore"]),
        .testTarget(name: "PulseAnalyticsTests", dependencies: ["PulseAnalytics", "PulseStore"]),
        .testTarget(name: "PulseFeaturesTests", dependencies: ["PulseFeatures", "PulseAnalytics", "PulseStore", "WhoopProtocol"]),
        .testTarget(name: "PulseIntegrationsTests", dependencies: ["PulseIntegrations", "PulseStore", "WhoopProtocol"]),
        .testTarget(name: "PulseECGTests", dependencies: ["PulseECG", "PulseStore"]),
        .testTarget(name: "PulseIntelligenceTests", dependencies: ["PulseIntelligence", "PulseAnalytics", "PulseStore"]),
    ]
)
