public import HTTP_Server

extension HTTP.Server.Crawl {
    public struct Violation: Sendable, Hashable {
        public let path: IETF.RFC.`9110`.Target

        public let law: Law

        public let detail: String

        public init(path: IETF.RFC.`9110`.Target, law: Law, detail: String) {
            self.path = path
            self.law = law
            self.detail = detail
        }
    }
}

extension HTTP.Server.Crawl.Violation: CustomStringConvertible {
    public var description: String { "\(path.reference ?? ""): \(law.text): \(detail)" }
}
