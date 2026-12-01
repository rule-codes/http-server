#if Hummingbird
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #elseif canImport(Musl)
        import Musl
    #endif

    extension Responder {
        public enum Event: Sendable, Equatable {
            case started(host: String, port: Int)
            case answered(method: String, path: String, status: Int, after: Duration)
            case cut(method: String, path: String, after: Duration)
            case stopped
        }
    }

    extension Responder.Event: CustomStringConvertible {
        public var description: String {
            switch self {
            case .started(let host, let port): "listening on \(host):\(port)"
            case .answered(let method, let path, let status, let after): "\(method) \(path) \(status) \(Self.milliseconds(after)) ms"
            case .cut(let method, let path, let after): "\(method) \(path) cut off after \(Self.milliseconds(after)) ms"
            case .stopped: "stopped"
            }
        }

        static func milliseconds(_ duration: Duration) -> Int64 {
            let (seconds, attoseconds) = duration.components
            return seconds * 1000 + attoseconds / 1_000_000_000_000_000
        }
    }

    extension Responder {
        public static let standardError: @Sendable (Event) -> Void = { event in
            _ = unsafe fputs("\(event)\n", stderr)
        }
    }
#endif
