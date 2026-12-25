#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server {
        public enum Event: Sendable, Equatable {
            case started(host: String, port: Int)
            case answered(method: String, path: String, status: Int, after: Swift.Duration)
            case cut(method: String, path: String, after: Swift.Duration)
            case refused(method: String, path: String)
            case stopped
        }
    }

    extension HTTP.Server.Event: CustomStringConvertible {
        public var description: String {
            switch self {
            case .started(let host, let port): "listening on \(host):\(port)"
            case .answered(let method, let path, let status, let after): "\(method) \(path) \(status) \(Self.milliseconds(after)) ms"
            case .cut(let method, let path, let after): "\(method) \(path) cut off after \(Self.milliseconds(after)) ms"
            case .refused(let method, let path): "\(method) \(path) refused its own answer: its head or trailers cannot be written"
            case .stopped: "stopped"
            }
        }

        static func milliseconds(_ duration: Swift.Duration) -> Int64 {
            let (seconds, attoseconds) = duration.components
            return seconds * 1000 + attoseconds / 1_000_000_000_000_000
        }
    }

    extension HTTP.Server.Event: Swift.Hashable {}
#endif
