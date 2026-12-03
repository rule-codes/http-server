#if Hummingbird
    import Byte
    public import HTTP
    public import HTTP_Server
    import ISO_9945_Kernel_Terminal
    import Terminal

    extension HTTP.Server {
        /// What a responder logs: one event per request, and when its server starts and stops.
        public enum Event: Sendable, Equatable {
            case started(host: String, port: Int)
            case answered(method: String, path: String, status: Int, after: Swift.Duration)
            case cut(method: String, path: String, after: Swift.Duration)
            case stopped
        }
    }

    extension HTTP.Server.Event: CustomStringConvertible {
        public var description: String {
            switch self {
            case .started(let host, let port): "listening on \(host):\(port)"
            case .answered(let method, let path, let status, let after): "\(method) \(path) \(status) \(Self.milliseconds(after)) ms"
            case .cut(let method, let path, let after): "\(method) \(path) cut off after \(Self.milliseconds(after)) ms"
            case .stopped: "stopped"
            }
        }

        static func milliseconds(_ duration: Swift.Duration) -> Int64 {
            let (seconds, attoseconds) = duration.components
            return seconds * 1000 + attoseconds / 1_000_000_000_000_000
        }
    }

    extension HTTP.Server.Responder {
        public static let standardError: @Sendable (HTTP.Server.Event) -> Void = { event in
            do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                try Terminal.Stream.stderr.write([Byte](utf8: "\(event)\n"))
            } catch {}
        }
    }
#endif
