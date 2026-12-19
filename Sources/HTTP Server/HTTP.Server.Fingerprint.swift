public import HTTP
public import IETF_RFC_3986

extension HTTP.Server {
    public struct Fingerprint: Sendable, Hashable {
        public let prefix: String

        public let suffix: String

        public init(prefix: String, suffix: String) {
            self.prefix = prefix
            self.suffix = suffix
        }
    }
}

extension HTTP.Server.Fingerprint {
    public func contains(_ location: IETF.RFC.`3986`.URI.Path) -> Bool {
        let path = location.description
        return path.hasPrefix(prefix) && path.hasSuffix(suffix) && path.count >= prefix.count + suffix.count
    }
}
