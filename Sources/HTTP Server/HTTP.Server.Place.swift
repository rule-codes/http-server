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
        var labels = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let first {
            guard labels.first == first.lowercased() else { return nil }
            labels.removeFirst()
        }
        let rest = labels.joined(separator: ".")
        if rest == domain || rest == "localhost" {
            self = .root
            return
        }
        guard labels.count >= 2, !labels[0].isEmpty else { return nil }
        let under = labels.dropFirst().joined(separator: ".")
        guard under == domain || under == "localhost" else { return nil }
        self = .label(labels[0])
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
