// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AppleTVRemote",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/adam-fowler/swift-srp", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-protobuf", from: "1.28.0"),
    ],
    targets: [
        .executableTarget(
            name: "AppleTVRemote",
            dependencies: [
                .product(name: "SRP", package: "swift-srp"),
                .product(name: "SwiftProtobuf", package: "swift-protobuf"),
            ],
            path: "Sources/AppleTVRemote",
            exclude: ["Info.plist"],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker", "Sources/AppleTVRemote/Info.plist"]),
            ]
        ),
        .testTarget(
            name: "AppleTVRemoteTests",
            dependencies: ["AppleTVRemote"],
            path: "Tests/AppleTVRemoteTests"
        ),
    ]
)
