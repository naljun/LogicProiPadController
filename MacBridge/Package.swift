// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "LogicProMIDIRecordBridge",
    platforms: [.macOS(.v13)],
    products: [
        .executable(
            name: "LogicProMIDIRecordBridge",
            targets: ["LogicProMIDIRecordBridge"]
        )
    ],
    targets: [
        .target(
            name: "BridgeProtocol"
        ),
        .executableTarget(
            name: "LogicProMIDIRecordBridge",
            dependencies: ["BridgeProtocol"]
        ),
        .testTarget(
            name: "LogicProMIDIRecordBridgeTests",
            dependencies: ["LogicProMIDIRecordBridge", "BridgeProtocol"]
        )
    ]
)
