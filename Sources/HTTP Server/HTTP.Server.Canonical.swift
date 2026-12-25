public import Byte
public import HTTP
public import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Canonical: Sendable {
        public let base: String

        public let moved: Set<String>

        public let sole: String?

        public init?(origin: IETF.RFC.`3986`.URI, aliases: [String] = []) {
            guard let domain = origin.host?.registeredNameValue?.lowercased(), !domain.isEmpty else { return nil }
            var base = origin.description
            while base.hasSuffix("/") { base.removeLast() }
            self.base = base
            self.moved = Set(["www." + domain] + aliases.map { $0.lowercased() }.flatMap { [$0, "www." + $0] })
            self.sole = nil
        }

        public init?(only origin: IETF.RFC.`3986`.URI) {
            guard let domain = origin.host?.registeredNameValue?.lowercased(), !domain.isEmpty else { return nil }
            var base = origin.description
            while base.hasSuffix("/") { base.removeLast() }
            self.base = base
            self.moved = []
            self.sole = domain
        }
    }
}

extension HTTP.Server.Canonical {
    public func answer<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        guard let host = request.headers.first(.host).map({ HTTP.Server.name(ofHost: $0.text) }) else { return nil }
        let status: IETF.RFC.`9110`.Status
        if let sole {
            guard host != sole || isDowngraded(request.headers) else { return nil }
            status = .permanentRedirect
        } else {
            guard moved.contains(host) else { return nil }
            status = .movedPermanently
        }
        var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: status, headers: [], content: [])
        answer.headers.append(
            IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: base + (request.target.reference ?? "/")))
        )
        return answer
    }

    private func isDowngraded(_ headers: IETF.RFC.`9110`.Message.Headers) -> Bool {
        base.hasPrefix("https:") && HTTP.Server.appended(HTTP.Server.scheme, in: headers)?.lowercased() == "http"
    }
}

extension HTTP.Server.Canonical: Swift.Equatable {}
extension HTTP.Server.Canonical: Swift.Hashable {}
