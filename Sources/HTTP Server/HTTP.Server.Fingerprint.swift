public import HTTP

extension HTTP.Server {
    /// The paths of one asset whose name holds a fingerprint, such as `/style.` and `.css`: a path of that shape
    /// that is not the current one is an old fingerprint and answers 404, so it is never kept as the new content.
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
    // swift-linter:disable:next raw concept
    // REASON: a URL's path on the site, written with / and not a file path
    public func contains(_ path: String) -> Bool {
        path.hasPrefix(prefix) && path.hasSuffix(suffix) && path.count >= prefix.count + suffix.count
    }
}
