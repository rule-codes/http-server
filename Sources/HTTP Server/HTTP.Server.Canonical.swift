public import Byte
public import HTTP
public import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Canonical: Sendable {
        public let base: String

        public let moved: Set<String>

        public init?(origin: IETF.RFC.`3986`.URI, aliases: [String] = []) {
            guard let domain = origin.host?.registeredNameValue?.lowercased(), !domain.isEmpty else { return nil }
            var base = origin.description
            while base.hasSuffix("/") { base.removeLast() }
            self.base = base
            self.moved = Set(["www." + domain] + aliases.map { $0.lowercased() }.flatMap { [$0, "www." + $0] })
        }
    }
}

extension HTTP.Server.Canonical {
    public func answer<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        guard let host = request.headers[.host].first.map({ HTTP.Server.name(ofHost: $0.text) }), moved.contains(host) else {
            return nil
        }
        var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .movedPermanently, headers: [], content: [])
        answer.headers.append(
            IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: base + (request.target.reference ?? "/")))
        )
        return answer
    }
}

extension HTTP.Server.Canonical: Swift.Equatable {}
extension HTTP.Server.Canonical: Swift.Hashable {}
