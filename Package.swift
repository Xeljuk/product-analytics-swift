// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ProductAnalyticsCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "ProductAnalyticsCore",
            targets: ["ProductAnalyticsCore"]
        ),
        .library(
            name: "ProductAnalyticsDebug",
            targets: ["ProductAnalyticsDebug"]
        ),
        .library(
            name: "ProductAnalyticsTransport",
            targets: ["ProductAnalyticsTransport"]
        ),
        .library(
            name: "ProductAnalyticsFirebase",
            targets: ["ProductAnalyticsFirebase"]
        ),
        .library(
            name: "ProductAnalyticsSwiftUI",
            targets: ["ProductAnalyticsSwiftUI"]
        ),
    ],
    targets: [
        .target(name: "ProductAnalyticsCore"),
        .target(
            name: "ProductAnalyticsDebug",
            dependencies: ["ProductAnalyticsCore"]
        ),
        .target(
            name: "ProductAnalyticsTransport",
            dependencies: ["ProductAnalyticsCore"]
        ),
        .target(
            name: "ProductAnalyticsFirebase",
            dependencies: ["ProductAnalyticsCore"]
        ),
        .target(
            name: "ProductAnalyticsSwiftUI",
            dependencies: ["ProductAnalyticsCore"]
        ),
        .testTarget(
            name: "ProductAnalyticsCoreTests",
            dependencies: [
                "ProductAnalyticsCore",
                "ProductAnalyticsDebug",
                "ProductAnalyticsTransport",
                "ProductAnalyticsFirebase",
                "ProductAnalyticsSwiftUI",
            ]
        ),
    ]
)
