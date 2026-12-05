public import HTTP
public import IETF_RFC_1035
public import IETF_RFC_3986

extension HTTP.Server {
    /// Where a request's host sits under a site's domain: at the domain itself, or at one label in front of it.
    /// `localhost` stands in for the domain, so the same names work on a developer's machine.
    public enum Place: Sendable, Hashable {
        /// The domain itself, such as `example.com`, or `feed.example.com` when the first label is `feed`.
        case root

        /// One label in front of the domain, lowercased: `nl` for `nl.example.com`, or for `feed.nl.example.com`
        /// when the first label is `feed`.
        case label(String)
    }
}

extension HTTP.Server.Place {
    /// The place of `host` under `domain`, or nil when the host is not under it. With `first`, the host must begin
    /// with that label, and the place is read after it.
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
