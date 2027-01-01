#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Exchange
    public import HTTP_Server
    public import IETF_RFC_9110

    extension HTTP.Server {
        public struct Redaction: Swift.Hashable, Sendable {
            public let fields: HTTP.Exchange.Redaction

            public let query: [String]

            public let prefixes: [String]

            public init(
                fields: [IETF.RFC.`9110`.Field.Name] = [.authorization, .cookie],
                cookies: [String] = [],
                query: [String] = [],
                prefixes: [String] = []
            ) {
                self.fields = HTTP.Exchange.Redaction(fields: fields, cookies: cookies)
                self.query = query
                self.prefixes = prefixes
            }
        }
    }

    extension HTTP.Server.Redaction {
        public func redacted(_ event: HTTP.Server.Event) -> HTTP.Server.Event {
            switch event {
            case .answered(let method, let path, let status, let after): .answered(method: method, path: redacted(path), status: status, after: after)
            case .cut(let method, let path, let status, let after): .cut(method: method, path: redacted(path), status: status, after: after)
            case .unwritable(let method, let path): .unwritable(method: method, path: redacted(path))
            case .started, .refused, .stopped: event
            }
        }

        public func redacted(_ headers: IETF.RFC.`9110`.Message.Headers) -> IETF.RFC.`9110`.Message.Headers {
            fields.redacted(headers)
        }

        public func redacted(_ target: String) -> String {
            if let prefix = prefixes.first(where: target.hasPrefix), target != prefix { return "\(prefix)\(HTTP.Exchange.Redaction.placeholder)" }
            guard !query.isEmpty, let mark = target.firstIndex(of: "?") else { return target }
            let asked = target[mark...]
            let (fields, fragment) = if let hash = asked.firstIndex(of: "#") { (asked[..<hash], asked[hash...]) } else { (asked, "") }
            let pairs = fields.dropFirst().split(separator: "&", omittingEmptySubsequences: false).map { pair in
                guard let equals = pair.firstIndex(of: "="), query.contains(String(pair[..<equals])) else { return String(pair) }
                return "\(pair[..<equals])=\(HTTP.Exchange.Redaction.placeholder)"
            }
            return "\(target[..<mark])?\(pairs.joined(separator: "&"))\(fragment)"
        }
    }
#endif
