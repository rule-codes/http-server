#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder {
        public enum Error: Swift.Error, Sendable, Equatable {
            case unbound(host: String, port: Int, reason: String)
            case failed(String)
        }
    }

    extension HTTP.Server.Responder.Error: CustomStringConvertible {
        public var description: String {
            switch self {
            case .unbound(let host, let port, let reason): "could not listen on \(host):\(port): \(reason)"
            case .failed(let reason): reason
            }
        }
    }
#endif
