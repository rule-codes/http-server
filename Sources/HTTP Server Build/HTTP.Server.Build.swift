#if Build
    public import Byte
    public import Git
    public import HTTP
    public import HTTP_Server
    import IANA_Media_Types
    public import IETF_RFC_9110
    public import Time

    extension HTTP.Server {
        public struct Build: Sendable, Hashable {
            public let commit: Git.Object.ID?

            public let started: Time.Instant

            public init(commit: Git.Object.ID?, started: Time.Instant) {
                self.commit = commit
                self.started = started
            }
        }
    }

    extension HTTP.Server.Build {
        public init(head: String, started: Time.Instant) {
            self.init(commit: Git.Object.ID(rawValue: head.filter { !$0.isWhitespace }), started: started)
        }

        public static let path = "/build"

        public func answer<Content>(_ request: IETF.RFC.`9110`.Message.Request<Content>) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
            guard request.target.reference.map({ String($0.prefix { $0 != "?" }) }) == Self.path else { return nil }
            guard request.method == .get || request.method == .head else {
                return IETF.RFC.`9110`.Message.Response(status: .methodNotAllowed, type: .json).unstored().unindexed()
            }
            let content = request.method == .head ? [] : [Byte](utf8: json)
            return IETF.RFC.`9110`.Message.Response(status: .ok, type: .json, content: content).unstored().unindexed()
        }

        var json: String {
            let commit = commit.map { "\"\($0)\"" } ?? "null"
            return "{\"commit\":\(commit),\"started\":\(started.seconds)}"
        }
    }
#endif
