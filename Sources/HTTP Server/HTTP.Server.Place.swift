public import HTTP
public import IETF_RFC_1035
public import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Server {
    public enum Place: Sendable, Hashable {
        case root

        case label(String)
    }
}

extension HTTP.Server.Place {
    public init?(host: IETF.RFC.`3986`.URI.Host, domain: IETF.RFC.`1035`.Domain, first: String? = nil) {
        guard let name = host.registeredNameValue?.lowercased() else { return nil }
        let domain = domain.name.lowercased()
        var rest = Substring(name)
        if let first {
            let label = rest.prefix { $0 != "." }
            guard label == first.lowercased() else { return nil }
            rest = rest.dropFirst(label.count + 1)
        }
        if rest == domain || rest == "localhost" {
            self = .root
            return
        }
        guard let dot = rest.firstIndex(of: "."), dot > rest.startIndex else { return nil }
        let under = rest[rest.index(after: dot)...]
        guard under == domain || under == "localhost" else { return nil }
        self = .label(String(rest[..<dot]))
    }
}

extension HTTP.Server.Place {
    public init?<Content>(
        _ request: IETF.RFC.`9110`.Message.Request<Content>,
        domain: IETF.RFC.`1035`.Domain,
        first: String? = nil
    ) {
        guard let field = request.headers[.host].first?.description else { return nil }
        do throws(IETF.RFC.`3986`.URI.Host.Error) {
            let host = try IETF.RFC.`3986`.URI.Host(HTTP.Server.name(ofHost: field))
            self.init(host: host, domain: domain, first: first)
        } catch {
            return nil
        }
    }
}
