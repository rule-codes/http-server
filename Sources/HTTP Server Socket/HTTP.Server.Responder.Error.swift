#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder {
        public enum Error: Swift.Error, Swift.Hashable, Sendable {
            case unbound(host: String, port: Int, reason: String)
            case failed(String)
            case unsupportedAddressMechanism(versionFlag: String)
        }
    }

    extension HTTP.Server.Responder.Error: CustomStringConvertible {
        public var description: String {
            switch self {
            case .unbound(let host, let port, let reason):
                let prefix = "could not listen on "
                let port = String(port)
                var text = String()
                text.reserveCapacity(prefix.utf8.count + host.utf8.count + port.utf8.count + reason.utf8.count + 3)
                text += prefix
                text += host
                text += ":"
                text += port
                text += ": "
                text += reason
                return text

            case .failed(let reason):
                return reason

            case .unsupportedAddressMechanism(let versionFlag):
                return "address mechanism not supported: version \(versionFlag)"
            }
        }
    }
#endif
