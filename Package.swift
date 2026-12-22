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
        .library(name: "HTTP Server Command", targets: ["HTTP Server Command"]),
        .library(name: "HTTP Server Hummingbird", targets: ["HTTP Server Hummingbird"]),
        .library(name: "HTTP Server Socket", targets: ["HTTP Server Socket"]),
        .library(name: "HTTP Server Crawl", targets: ["HTTP Server Crawl"]),
    ],
    traits: [
        .trait(name: "Command", description: "The options of a command that serves: the address and port it listens on, and the words for a port that is taken"),
        .trait(name: "Hummingbird", description: "A Hummingbird responder built from a function of an RFC 9110 request to an RFC 9110 response"),
        .trait(name: "Socket", description: "A responder that serves HTTP/1.1 over socket, stream and RFC 9112, built from the same function"),
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/async", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/clock", branch: "main"),
        .package(url: "https://github.com/rule-codes/command", branch: "main"),
        .package(url: "https://github.com/rule-codes/http", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9945", branch: "main", traits: ["Terminal"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9110", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/iana-media-types", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9111", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-1035", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-1951", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-21320", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-3986", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-6265", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-4007", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-4291", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-6797", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-768", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-791", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-7034", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9309", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9923", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-csp3", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-referrer-policy", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-fetch", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-html", branch: "main"),
        .package(url: "https://github.com/rule-codes/google-robots-meta-tag", branch: "main"),
        .package(url: "https://github.com/rule-codes/terminal", branch: "main"),
        .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/ownership", branch: "main"),
        .package(url: "https://github.com/rule-codes/stream", branch: "main"),
        .package(url: "https://github.com/rule-codes/io", branch: "main"),
        .package(url: "https://github.com/rule-codes/ip-address", branch: "main"),
        .package(
            url: "https://github.com/rule-codes/socket",
            branch: "main",
            traits: [
                .trait(name: "Event", condition: .when(traits: ["Socket"])),
                .trait(name: "IPAddress", condition: .when(traits: ["Socket"])),
            ]
        ),
        .package(
            url: "https://github.com/rule-codes/ietf-rfc-9112",
            branch: "main",
            traits: [.defaults, .trait(name: "Coder", condition: .when(traits: ["Socket"]))]
        ),
        .package(url: "https://github.com/apple/swift-http-types.git", from: "1.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", exact: "2.28.1"),
        .package(url: "https://github.com/apple/swift-log.git", from: "1.6.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.80.0"),
        .package(url: "https://github.com/swift-server/swift-service-lifecycle.git", from: "2.6.0"),
    ],
    targets: [
        .target(
            name: "HTTP Server Gzip",
            dependencies: [
                .product(name: "Byte", package: "byte"),
                .product(name: "IETF RFC 1951", package: "ietf-rfc-1951"),
                .product(name: "ISO 21320", package: "iso-21320"),
            ]
        ),
        .target(
            name: "HTTP Server",
            dependencies: [
                .target(name: "HTTP Server Gzip"),
                .product(name: "Clock Concurrency", package: "clock"),
                .product(name: "Byte", package: "byte"),
                .product(name: "HTTP", package: "http"),
                .product(name: "IETF RFC 1035", package: "ietf-rfc-1035"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 4007", package: "ietf-rfc-4007"),
                .product(name: "IETF RFC 4291", package: "ietf-rfc-4291"),
                .product(name: "IETF RFC 791", package: "ietf-rfc-791"),
                .product(name: "IETF RFC 6265", package: "ietf-rfc-6265"),
                .product(name: "IETF RFC 6797", package: "ietf-rfc-6797"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "IANA Media Types", package: "iana-media-types"),
                .product(name: "IETF RFC 9111", package: "ietf-rfc-9111"),
                .product(name: "IETF RFC 9309", package: "ietf-rfc-9309"),
                .product(name: "IETF RFC 9923", package: "ietf-rfc-9923"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "W3C CSP3", package: "w3c-csp3"),
                .product(name: "W3C Referrer Policy", package: "w3c-referrer-policy"),
                .product(name: "WHATWG Fetch", package: "whatwg-fetch"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
                .product(name: "WHATWG HTML", package: "whatwg-html"),
                .product(name: "Google Robots Meta Tag", package: "google-robots-meta-tag"),
            ]
        ),
        .target(
            name: "HTTP Server Hummingbird",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["Hummingbird"])),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Hummingbird"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Hummingbird"])),
                .product(
                    name: "ISO 9945 Kernel Terminal",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Hummingbird"])
                ),
                .product(name: "Terminal", package: "terminal", condition: .when(traits: ["Hummingbird"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Hummingbird"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Hummingbird"])),
                .product(name: "HTTPTypes", package: "swift-http-types", condition: .when(traits: ["Hummingbird"])),
                .product(name: "Hummingbird", package: "hummingbird", condition: .when(traits: ["Hummingbird"])),
                .product(name: "Logging", package: "swift-log", condition: .when(traits: ["Hummingbird"])),
                .product(name: "NIOCore", package: "swift-nio", condition: .when(traits: ["Hummingbird"])),
                .product(name: "ServiceLifecycle", package: "swift-service-lifecycle", condition: .when(traits: ["Hummingbird"])),
            ]
        ),
        .target(
            name: "HTTP Server Socket",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["Socket"])),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Socket"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(
                    name: "ISO 9945 Kernel Terminal",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Socket"])
                ),
                .product(name: "Terminal", package: "terminal", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 768", package: "ietf-rfc-768", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9112", package: "ietf-rfc-9112", condition: .when(traits: ["Socket"])),
                .product(name: "Cardinal", package: "cardinal", condition: .when(traits: ["Socket"])),
                .product(name: "IO", package: "io", condition: .when(traits: ["Socket"])),
                .product(name: "IP Address", package: "ip-address", condition: .when(traits: ["Socket"])),
                .product(name: "Ownership", package: "ownership", condition: .when(traits: ["Socket"])),
                .product(name: "Socket", package: "socket", condition: .when(traits: ["Socket"])),
                .product(name: "Socket Event", package: "socket", condition: .when(traits: ["Socket"])),
                .product(name: "Socket IP Address", package: "socket", condition: .when(traits: ["Socket"])),
                .product(name: "Stream", package: "stream", condition: .when(traits: ["Socket"])),
            ]
        ),
        .target(
            name: "HTTP Server Command",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "Command", package: "command", condition: .when(traits: ["Command"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Command"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Command"])),
                .product(name: "IETF RFC 791", package: "ietf-rfc-791", condition: .when(traits: ["Command"])),
            ]
        ),
        .target(
            name: "HTTP Server Crawl",
            dependencies: [
                .product(name: "Cardinal", package: "cardinal"),
                .target(name: "HTTP Server"),
                .product(name: "IANA Media Types", package: "iana-media-types"),
            ]
        ),
        .testTarget(
            name: "HTTP Server Tests",
            dependencies: [
                .product(name: "Cardinal", package: "cardinal"),
                .product(name: "IETF RFC 1951", package: "ietf-rfc-1951"),
                .product(name: "ISO 21320", package: "iso-21320"),
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Crawl"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "HTTP", package: "http"),
                .product(name: "IETF RFC 1035", package: "ietf-rfc-1035"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "IANA Media Types", package: "iana-media-types"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "W3C CSP3", package: "w3c-csp3"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
            ]
        ),
        .testTarget(
            name: "HTTP Server Command Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Command"),
                .product(name: "Command", package: "command", condition: .when(traits: ["Command"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Command"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Command"])),
                .product(name: "IETF RFC 791", package: "ietf-rfc-791", condition: .when(traits: ["Command"])),
            ]
        ),
        .testTarget(
            name: "HTTP Server Hummingbird Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Hummingbird"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "HTTP", package: "http"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "HTTPTypes", package: "swift-http-types", condition: .when(traits: ["Hummingbird"])),
                .product(name: "Hummingbird", package: "hummingbird", condition: .when(traits: ["Hummingbird"])),
                .product(name: "HummingbirdTesting", package: "hummingbird", condition: .when(traits: ["Hummingbird"])),
                .product(name: "ServiceLifecycleTestKit", package: "swift-service-lifecycle", condition: .when(traits: ["Hummingbird"])),
            ]
        ),
        .testTarget(
            name: "HTTP Server Socket Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "HTTP", package: "http"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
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
