public import HTTP
public import HTTP_Server

extension HTTP.Server.Crawl {
    /// One way a crawled site breaks a law every site keeps.
    public struct Violation: Sendable, Hashable {
        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public let path: String

        public let law: Law

        public let detail: String

        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public init(path: String, law: Law, detail: String) {
            self.path = path
            self.law = law
            self.detail = detail
        }
    }
}

extension HTTP.Server.Crawl.Violation: CustomStringConvertible {
    public var description: String { "\(path): \(law.text): \(detail)" }
}
