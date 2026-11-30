// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AirTalkCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "AirTalkCore", targets: ["AirTalkCore"]),
        .executable(name: "local-lid", targets: ["local-lid"]),
    ],
    targets: [
        // Pure logic shared by the AirTalk app, AudioLab and the Mac tools: language vote, VAD, buffer helpers.
        .target(name: "AirTalkCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Mac CLI: runs the on-device pipeline over recorded clips and scores it (was tools/local_lid).
        .executableTarget(name: "local-lid", dependencies: ["AirTalkCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "AirTalkCoreTests", dependencies: ["AirTalkCore"]),
    ]
)
