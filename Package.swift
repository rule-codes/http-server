// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "http-server",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "HTTP Server", targets: ["HTTP Server"]),
        .library(name: "HTTP Delivery", targets: ["HTTP Delivery"]),
        .library(name: "HTTP Gzip", targets: ["HTTP Gzip"]),
        .library(name: "HTTP Health", targets: ["HTTP Health"]),
        .library(name: "HTTP Server Hummingbird", targets: ["HTTP Server Hummingbird"]),
        .library(name: "HTTP Site", targets: ["HTTP Site"]),
        .library(name: "HTTP Site Test Support", targets: ["HTTP Site Test Support"]),
    ],
    traits: [
        .trait(name: "Hummingbird", description: "A Hummingbird responder built from a function of an RFC 9110 request to an RFC 9110 response")
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/async", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/http-router", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9945", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9110", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9111", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-3986", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-6797", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-7034", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9309", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-csp3", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-referrer-policy", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-fetch", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-html", branch: "main"),
        .package(url: "https://github.com/rule-codes/google-robots-meta-tag", branch: "main"),
        .package(url: "https://github.com/rule-codes/terminal", branch: "main"),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", exact: "2.28.1"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.80.0"),
    ],
    targets: [
        .systemLibrary(name: "Zlib Shims"),
        .target(
            name: "HTTP Server",
            dependencies: [
                .product(name: "HTTP", package: "http-router")
            ]
        ),
        .target(
            name: "HTTP Gzip",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "Zlib Shims"),
            ]
        ),
        .target(
            name: "HTTP Delivery",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Gzip"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "RFC 9111", package: "ietf-rfc-9111"),
            ]
        ),
        .target(
            name: "HTTP Health",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .product(name: "Async Deadline", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
            ]
        ),
        .target(
            name: "HTTP Server Hummingbird",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .product(name: "Async Deadline", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(
                    name: "ISO 9945 Kernel Terminal",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux])
                ),
                .product(name: "Terminal", package: "terminal"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "Logging", package: "swift-log"),
                .product(name: "NIOCore", package: "swift-nio"),
            ]
        ),
        .target(
            name: "HTTP Site",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Delivery"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "RFC 6797", package: "ietf-rfc-6797"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "RFC 9111", package: "ietf-rfc-9111"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "W3C CSP3", package: "w3c-csp3"),
                .product(name: "W3C Referrer Policy", package: "w3c-referrer-policy"),
                .product(name: "WHATWG Fetch", package: "whatwg-fetch"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
                .product(name: "WHATWG HTML Shared", package: "whatwg-html"),
                .product(name: "Google Robots Meta Tag", package: "google-robots-meta-tag"),
            ]
        ),
        .target(
            name: "HTTP Site Test Support",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Site"),
                .product(name: "Byte", package: "byte"),
                .product(name: "IETF RFC 9309", package: "ietf-rfc-9309"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
            ]
        ),
        .testTarget(
            name: "HTTP Site Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Delivery"),
                .target(name: "HTTP Site"),
                .target(name: "HTTP Site Test Support"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "W3C CSP3", package: "w3c-csp3"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
            ]
        ),
        .testTarget(
            name: "HTTP Delivery Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Delivery"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
            ]
        ),
        .testTarget(
            name: "HTTP Health Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Health"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
            ]
        ),
        .testTarget(
            name: "HTTP Server Hummingbird Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "HTTP", package: "http-router"),
                .target(name: "HTTP Server Hummingbird"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdTesting", package: "hummingbird"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
