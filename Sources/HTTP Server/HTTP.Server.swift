import Google_Robots_Meta_Tag
public import HTTP
public import IETF_RFC_9110

extension HTTP {
    /// The namespace of http-server: RFC 9110 delivery, gzip, health, sites and a Hummingbird responder.
    public enum Server {}
}

extension HTTP.Server {
    /// The client's address as the one proxy in front of the site saw it: the last entry of the last
    /// `X-Forwarded-For` field. Earlier entries are the client's own word and are not trusted.
    public static func client(_ headers: IETF.RFC.`9110`.Message.Headers) -> String? {
        var last: Substring?
        for value in headers[forwarded] {
            if let entry = value.text.split(separator: ",").last { last = entry }
        }
        guard let last else { return nil }
        let client = String(last.filter { $0 != " " && $0 != "\t" })
        return client.isEmpty ? nil : client
    }

    static let forwarded = IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For")

    /// A Host field's name, lowercased, without its port.
    public static func name(ofHost field: String) -> String {
        if field.hasPrefix("[") {
            return String(field.prefix { $0 != "]" }) + "]"
        }
        return field.prefix { $0 != ":" }.lowercased()
    }

    static let robots = IETF.RFC.`9110`.Field.Name(unchecked: Google.Robots.Meta.Tag.header)

    static let noindex = Google.Robots.Meta.Tag([.noindex]).description

    /// Pages and JSON documents: the answers a search engine lists.
    public static func isListable(_ type: IETF.RFC.`9110`.MediaType) -> Bool {
        let type = (type.type.lowercased(), type.subtype.lowercased())
        return type == ("text", "html") || type == ("application", "json")
    }
}
