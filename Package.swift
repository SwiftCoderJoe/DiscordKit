// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiscordKit",
    platforms: [.macOS(.v13)],
    products: [.library(name: "DiscordKit", targets: ["DiscordKit"])],
    dependencies: [
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.21.2"),
        .package(url: "https://github.com/vapor/websocket-kit.git", from: "2.15.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.68.0"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.1"),
    ],
    targets: [
        .target(
            name: "DiscordKit",
            dependencies: [
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "WebSocketKit", package: "websocket-kit"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOWebSocket", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
            ]),
        .executableTarget(name: "EchoBot", dependencies: ["DiscordKit"], path: "Examples/EchoBot"),
        .testTarget(name: "DiscordKitTests", dependencies: ["DiscordKit"]),
    ]
)
