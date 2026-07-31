// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "ConsumerSmoke",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "ConsumerSmoke",
            dependencies: [
                .product(name: "ProductAnalyticsCore", package: "product-analytics-swift"),
                .product(name: "ProductAnalyticsDebug", package: "product-analytics-swift"),
                .product(name: "ProductAnalyticsFirebase", package: "product-analytics-swift"),
                .product(name: "ProductAnalyticsSwiftUI", package: "product-analytics-swift"),
            ]
        ),
    ]
)
