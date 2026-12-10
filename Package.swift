// swift-tools-version: 6.4
// Swift 6.0-6.3 cannot import current Apple SDKs; keep this aligned with the minimum supported Xcode toolchain.

import PackageDescription

let package = Package(
    name: "TagLibAudioMetadata",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "TagLibAudioMetadata",
            targets: ["TagLibAudioMetadata"]
        ),
        .library(
            name: "TagLibAudioMetadataLowLevel",
            targets: ["CTagLibBridge"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "TagLib",
            url: "https://github.com/ChrisLloydME/TagLibAudioMetadata/releases/download/taglib-binary-2.3.1-r3/TagLibAudioMetadataTagLib-2.3.1-apple-dynamic.xcframework.zip",
            checksum: "91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5"
        ),
        .target(
            name: "CTagLibBridge",
            dependencies: ["TagLib"],
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("Foundation"),
            ]
        ),
        .target(
            name: "CTagLibBridgeInternalAPI",
            dependencies: ["CTagLibBridge"],
            publicHeadersPath: "include"
        ),
        .target(
            name: "TagLibAudioMetadata",
            dependencies: ["CTagLibBridge", "CTagLibBridgeInternalAPI"]
        ),
        .testTarget(
            name: "TagLibAudioMetadataTests",
            dependencies: ["TagLibAudioMetadata", "CTagLibBridge", "CTagLibBridgeInternalAPI"],
            resources: [
                .process("Audio"),
                .process("Artwork"),
            ]
        ),
    ],
    cxxLanguageStandard: .gnucxx20
)
