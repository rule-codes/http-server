import Google_Robots_Meta_Tag
public import HTTP
public import IETF_RFC_9110

extension HTTP {
    public enum Server {}
}

extension HTTP.Server {
    public static func client(_ headers: IETF.RFC.`9110`.Message.Headers) -> String? {
        var last: Substring?
        for field in headers where field.name == forwarded {
            var text = field.value.text[...]
            while text.last == "," { text = text.dropLast() }
            if !text.isEmpty { last = text.lastIndex(of: ",").map { text[text.index(after: $0)...] } ?? text }
        }
        guard let last else { return nil }
        let client = String(last.filter { $0 != " " && $0 != "\t" })
        return client.isEmpty ? nil : client
    }

    static let forwarded = IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For")

    public static func name(ofHost field: String) -> String {
        if field.hasPrefix("[") {
            return String(field.prefix { $0 != "]" }) + "]"
        }
        return field.prefix { $0 != ":" }.lowercased()
    }

    static let robots = IETF.RFC.`9110`.Field.Name(unchecked: Google.Robots.Meta.Tag.header)

    static let noindex = Google.Robots.Meta.Tag([.noindex]).description

    static let unindexed = IETF.RFC.`9110`.Field(name: robots, value: IETF.RFC.`9110`.Field.Value(unchecked: noindex))

    public static func isListable(_ type: IETF.RFC.`9110`.MediaType) -> Bool {
        let type = (type.type.lowercased(), type.subtype.lowercased())
        return type == ("text", "html") || type == ("application", "json")
    }

    static func isListable(_ value: IETF.RFC.`9110`.Field.Value) -> Bool {
        if value == html.value || value == json.value { return true }
        if value == text.value { return false }
        return IETF.RFC.`9110`.MediaType(parsing: value.text).map(isListable) ?? false
    }

    static func forbidsIndex(_ directives: String) -> Bool {
        var rest = directives[...]
        while !rest.isEmpty {
            let end = rest.firstIndex(of: ",") ?? rest.endIndex
            if rest[..<end].trimmingPrefix(" ") == "noindex" { return true }
            rest = end == rest.endIndex ? rest[end...] : rest[rest.index(after: end)...]
        }
        return false
    }
}
