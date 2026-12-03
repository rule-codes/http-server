public import Byte
public import HTTP
public import HTTP_Server
public import RFC_3986
public import RFC_9110

extension HTTP.Server.Site {
    /// The site's one host. A request for its `www.` name or for an alias, or an alias's `www.` name, moves
    /// permanently to the same target on the canonical origin.
    public struct Canonical: Sendable {
        /// The canonical origin, without a trailing slash, such as `https://rule.law`.
        public let base: String

        /// The lowercased host names that move.
        public let moved: Set<String>

        public init?(origin: IETF.RFC.`3986`.URI, aliases: [String] = []) {
            guard let domain = origin.host?.registeredNameValue?.lowercased() else { return nil }
            var base = origin.description
            while base.hasSuffix("/") { base.removeLast() }
            self.base = base
            self.moved = Set(["www." + domain] + aliases.map { $0.lowercased() }.flatMap { [$0, "www." + $0] })
        }

        /// The move, when the request's Host names a host that moves.
        public func answer<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
            guard let host = request.headers[.host].first.map({ HTTP.Server.Site.name(ofHost: $0.rawValue) }), moved.contains(host) else {
                return nil
            }
            var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .movedPermanently, headers: [], content: [])
            answer.headers.append(
                IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: base + (request.target.reference ?? "/")))
            )
            return answer
        }
    }

    /// A Host field's name, lowercased, without its port.
    public static func name(ofHost field: String) -> String {
        if field.hasPrefix("[") {
            return String(field.prefix { $0 != "]" }) + "]"
        }
        return field.prefix { $0 != ":" }.lowercased()
    }
}
