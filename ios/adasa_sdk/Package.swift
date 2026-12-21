// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "adasa_sdk",
    platforms: [
        .iOS("15.0")
    ],
    products: [
        .library(name: "adasa-sdk", targets: ["adasa_sdk"])
    ],
    dependencies: [
        .package(name: "FlutterFramework", path: "../FlutterFramework")
    ],
    targets: [
        .target(
            name: "adasa_sdk",
            dependencies: [
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
