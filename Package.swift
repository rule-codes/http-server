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
        .library(name: "HTTP Server Build", targets: ["HTTP Server Build"]),
        .library(name: "HTTP Server Command", targets: ["HTTP Server Command"]),
        .library(name: "HTTP Server Socket", targets: ["HTTP Server Socket"]),
        .library(name: "HTTP Server Socket Test Support", targets: ["HTTP Server Socket Test Support"]),
        .library(name: "HTTP Server Crawl", targets: ["HTTP Server Crawl"]),
        .library(name: "HTTP Server Folder", targets: ["HTTP Server Folder"]),
    ],
    traits: [
        .trait(name: "Build", description: "What a running server says of itself: the commit it was built from and when it started"),
        .trait(name: "Command", description: "The options of a command that serves: the address and port it listens on, and the words for a port that is taken"),
        .trait(name: "Folder", description: "The assets of a site, read from a folder of files with the content type each file's extension names"),
        .trait(name: "Socket", description: "A responder that serves HTTP/1.1 and HTTP/2 over socket, stream, RFC 9112 and RFC 9113, built from the same function"),
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/addition", branch: "main"),
        .package(url: "https://github.com/rule-codes/async", branch: "main", traits: ["Semaphore"]),
        .package(url: "https://github.com/rule-codes/async-sequence", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/clock", branch: "main"),
        .package(url: "https://github.com/rule-codes/command", branch: "main"),
        .package(url: "https://github.com/rule-codes/either", branch: "main"),
        .package(url: "https://github.com/rule-codes/file-system", branch: "main"),
        .package(url: "https://github.com/rule-codes/git", branch: "main"),
        .package(url: "https://github.com/rule-codes/time", branch: "main"),
        .package(
            url: "https://github.com/rule-codes/http",
            branch: "main",
            traits: ["Place", .trait(name: "Exchange", condition: .when(traits: ["Socket"]))]
        ),
        .package(url: "https://github.com/rule-codes/iso-9945", branch: "main", traits: ["Terminal"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9110", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/iana-media-types", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9111", branch: "main", traits: ["Coder"]),
        .package(url: "https://github.com/rule-codes/ietf-rfc-1035", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-1952", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-3986", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-4291", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-6797", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-768", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-791", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-7034", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-7541", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9113", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9309", branch: "main"),
        .package(url: "https://github.com/rule-codes/ietf-rfc-9923", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-csp", branch: "main"),
        .package(url: "https://github.com/rule-codes/w3c-referrer-policy", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-fetch", branch: "main"),
        .package(url: "https://github.com/rule-codes/whatwg-html", branch: "main"),
        .package(url: "https://github.com/rule-codes/google-robots-meta-tag", branch: "main"),
        .package(url: "https://github.com/rule-codes/terminal", branch: "main"),
        .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/kernel", branch: "main"),
        .package(url: "https://github.com/rule-codes/thread", branch: "main", traits: ["Event"]),
        .package(url: "https://github.com/rule-codes/process", branch: "main", traits: ["IO"]),
        .package(url: "https://github.com/rule-codes/ownership", branch: "main"),
        .package(url: "https://github.com/rule-codes/stream", branch: "main"),
        .package(url: "https://github.com/rule-codes/subtraction", branch: "main"),
        .package(url: "https://github.com/rule-codes/io", branch: "main"),
        .package(url: "https://github.com/rule-codes/ip-address", branch: "main"),
        .package(url: "https://github.com/rule-codes/product", branch: "main", traits: ["Macro"]),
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
        .package(url: "https://github.com/rule-codes/standard-library-extensions", branch: "main"),
    ],
    targets: [
        .target(
            name: "HTTP Server",
            dependencies: [
                .product(name: "Async", package: "async"),
                .product(name: "Async Semaphore", package: "async"),
                .product(name: "Async Sequence", package: "async-sequence"),
                .product(name: "IETF RFC 1952", package: "ietf-rfc-1952"),
                .product(name: "Clock Concurrency", package: "clock"),
                .product(name: "Byte", package: "byte"),
                .product(name: "Cardinal", package: "cardinal"),
                .product(name: "Either", package: "either"),
                .product(name: "HTTP", package: "http"),
                .product(name: "HTTP Place", package: "http"),
                .product(name: "IETF RFC 1035", package: "ietf-rfc-1035"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 4291", package: "ietf-rfc-4291"),
                .product(name: "IETF RFC 791", package: "ietf-rfc-791"),
                .product(name: "IETF RFC 6797", package: "ietf-rfc-6797"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "IANA Media Types", package: "iana-media-types"),
                .product(name: "IETF RFC 9111", package: "ietf-rfc-9111"),
                .product(name: "IETF RFC 9309", package: "ietf-rfc-9309"),
                .product(name: "IETF RFC 9923", package: "ietf-rfc-9923"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "W3C CSP", package: "w3c-csp"),
                .product(name: "W3C Referrer Policy", package: "w3c-referrer-policy"),
                .product(name: "WHATWG Fetch", package: "whatwg-fetch"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
                .product(name: "WHATWG HTML", package: "whatwg-html"),
                .product(name: "Google Robots Meta Tag", package: "google-robots-meta-tag"),
            ]
        ),
        .target(
            name: "HTTP Server Build",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Build"])),
                .product(name: "Git", package: "git", condition: .when(traits: ["Build"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Build"])),
                .product(name: "IANA Media Types", package: "iana-media-types", condition: .when(traits: ["Build"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Build"])),
                .product(name: "Time", package: "time", condition: .when(traits: ["Build"])),
            ]
        ),
        .target(
            name: "HTTP Server Socket",
            dependencies: [
                .product(name: "Addition", package: "addition", condition: .when(traits: ["Socket"])),
                .product(name: "Subtraction", package: "subtraction", condition: .when(traits: ["Socket"])),
                .target(name: "HTTP Server"),
                .product(name: "Async Shutdown", package: "async", condition: .when(traits: ["Socket"])),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["Socket"])),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Socket"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(name: "HTTP Exchange", package: "http", condition: .when(traits: ["Socket"])),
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
                .product(name: "IETF RFC 7541", package: "ietf-rfc-7541", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9113", package: "ietf-rfc-9113", condition: .when(traits: ["Socket"])),
                .product(name: "Cardinal", package: "cardinal", condition: .when(traits: ["Socket"])),
                .product(name: "IO", package: "io", condition: .when(traits: ["Socket"])),
                .product(name: "IP Address", package: "ip-address", condition: .when(traits: ["Socket"])),
                .product(name: "Kernel", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(
                    name: "Kernel Signal",
                    package: "kernel",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Socket"])
                ),
                .product(name: "Ownership", package: "ownership", condition: .when(traits: ["Socket"])),
                .product(name: "Product Macro", package: "product", condition: .when(traits: ["Socket"])),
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
            name: "HTTP Server Folder",
            dependencies: [
                .target(name: "HTTP Server"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Folder"])),
                .product(name: "File System", package: "file-system", condition: .when(traits: ["Folder"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Folder"])),
                .product(name: "IANA Media Types", package: "iana-media-types", condition: .when(traits: ["Folder"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Folder"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Folder"])),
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
                .product(name: "Async", package: "async"),
                .product(name: "Cardinal", package: "cardinal"),
                .product(name: "IETF RFC 1952", package: "ietf-rfc-1952"),
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Crawl"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Byte", package: "byte"),
                .product(name: "HTTP", package: "http"),
                .product(name: "HTTP Place", package: "http"),
                .product(name: "IETF RFC 1035", package: "ietf-rfc-1035"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "IETF RFC 9111", package: "ietf-rfc-9111"),
                .product(name: "IANA Media Types", package: "iana-media-types"),
                .product(name: "IETF RFC 7034", package: "ietf-rfc-7034"),
                .product(name: "W3C CSP", package: "w3c-csp"),
                .product(name: "WHATWG HTML Cross Origin Opener Policy", package: "whatwg-html"),
                .product(name: "Standard Library Extensions Test Support", package: "standard-library-extensions"),
            ]
        ),
        .testTarget(
            name: "HTTP Server Build Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Build"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Build"])),
                .product(name: "Git", package: "git", condition: .when(traits: ["Build"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Build"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Build"])),
                .product(name: "Time", package: "time", condition: .when(traits: ["Build"])),
                .product(name: "Standard Library Extensions Test Support", package: "standard-library-extensions", condition: .when(traits: ["Build"])),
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
        .executableTarget(
            name: "_Slow Test Process",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Socket"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Socket"])),
                .product(
                    name: "ISO 9945 Kernel Terminal",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Socket"])
                ),
                .product(name: "Terminal", package: "terminal", condition: .when(traits: ["Socket"])),
            ],
            path: "Tests/_Slow Test Process"
        ),
        .executableTarget(
            name: "_Serve Test Process",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Socket"])),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Socket"])),
                .product(
                    name: "ISO 9945 Kernel Terminal",
                    package: "iso-9945",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Socket"])
                ),
                .product(name: "Kernel", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(
                    name: "Kernel Signal",
                    package: "kernel",
                    condition: .when(platforms: [.macOS, .iOS, .tvOS, .watchOS, .visionOS, .linux], traits: ["Socket"])
                ),
                .product(name: "Terminal", package: "terminal", condition: .when(traits: ["Socket"])),
            ],
            path: "Tests/_Serve Test Process"
        ),
        .target(
            name: "HTTP Server Socket Test Support",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(name: "ISO 9945 Kernel Test Support", package: "iso-9945", condition: .when(traits: ["Socket"])),
                .product(name: "Kernel", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(name: "Kernel Event", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(name: "Stream Test Support", package: "stream", condition: .when(traits: ["Socket"])),
                .product(name: "Thread Event", package: "thread", condition: .when(traits: ["Socket"])),
                .product(name: "Thread Event Stream", package: "thread", condition: .when(traits: ["Socket"])),
            ],
            path: "Tests/Support"
        ),
        .testTarget(
            name: "HTTP Server Socket Live Tests",
            dependencies: [
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .target(name: "HTTP Server Socket Test Support"),
                .product(name: "HTTP", package: "http", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110", condition: .when(traits: ["Socket"])),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["Socket"])),
                .product(name: "Process", package: "process", condition: .when(traits: ["Socket"])),
                .product(name: "Stream", package: "stream", condition: .when(traits: ["Socket"])),
                .product(name: "Stream Test Support", package: "stream", condition: .when(traits: ["Socket"])),
                .product(name: "Thread Event Stream", package: "thread", condition: .when(traits: ["Socket"])),
                .product(name: "Standard Library Extensions Test Support", package: "standard-library-extensions"),
            ]
        ),
        .testTarget(
            name: "HTTP Server Socket Tests",
            dependencies: [
                .product(name: "Thread Event Stream", package: "thread", condition: .when(traits: ["Socket"])),
                .target(name: "HTTP Server"),
                .target(name: "HTTP Server Socket"),
                .target(name: "HTTP Server Socket Test Support"),
                .product(name: "Async Promise", package: "async"),
                .product(name: "Async Shutdown", package: "async", condition: .when(traits: ["Socket"])),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["Socket"])),
                .product(name: "Byte", package: "byte"),
                .product(name: "Either", package: "either"),
                .product(name: "HTTP", package: "http"),
                .product(name: "IETF RFC 3986", package: "ietf-rfc-3986"),
                .product(name: "IETF RFC 9110", package: "ietf-rfc-9110"),
                .product(name: "IETF RFC 9112", package: "ietf-rfc-9112", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 7541", package: "ietf-rfc-7541", condition: .when(traits: ["Socket"])),
                .product(name: "IETF RFC 9113", package: "ietf-rfc-9113", condition: .when(traits: ["Socket"])),
                .product(name: "IO", package: "io", condition: .when(traits: ["Socket"])),
                .product(name: "Kernel", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(name: "Kernel Event", package: "kernel", condition: .when(traits: ["Socket"])),
                .product(name: "Ownership", package: "ownership", condition: .when(traits: ["Socket"])),
                .product(name: "Process", package: "process", condition: .when(traits: ["Socket"])),
                .product(name: "Cardinal", package: "cardinal", condition: .when(traits: ["Socket"])),
                .product(name: "Socket", package: "socket", condition: .when(traits: ["Socket"])),
                .product(name: "Socket Event", package: "socket", condition: .when(traits: ["Socket"])),
                .product(name: "Stream", package: "stream", condition: .when(traits: ["Socket"])),
                .product(name: "Stream Test Support", package: "stream", condition: .when(traits: ["Socket"])),
                .target(name: "HTTP Server Folder", condition: .when(traits: ["Folder"])),
                .product(name: "File System", package: "file-system", condition: .when(traits: ["Folder"])),
                .product(name: "File System Test Support", package: "file-system", condition: .when(traits: ["Folder"])),
                .product(name: "Standard Library Extensions Test Support", package: "standard-library-extensions"),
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
