import Byte
import Google_Robots_Meta_Tag
public import HTTP
import IANA_Media_Types
package import IETF_RFC_3986
import IETF_RFC_4291
import IETF_RFC_791
public import IETF_RFC_9110
import IETF_RFC_9111

extension HTTP {
    public enum Server {}
}

extension HTTP.Server {
    package static let longest: Duration = .seconds(3_155_760_000)
}

extension HTTP.Server {
    public static func client(_ headers: IETF.RFC.`9110`.Message.Headers) -> String? {
        appended(forwarded, in: headers)
    }

    static func appended(_ name: IETF.RFC.`9110`.Field.Name, in headers: IETF.RFC.`9110`.Message.Headers) -> String? {
        var last: Substring?
        for field in headers where field.name == name {
            var text = Substring(field.value.text)
            while text.last == "," { text = text.dropLast() }
            if let comma = text.lastIndex(of: ",") { last = text[comma...].dropFirst() } else if !text.isEmpty { last = text }
        }
        guard let last else { return nil }
        let value = String(last.filter { $0 != " " && $0 != "\t" })
        return value.isEmpty ? nil : value
    }

    static let forwarded = IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For")

    static let scheme = IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-Proto")

    package static func name(of host: IETF.RFC.`3986`.URI.Host) -> String {
        switch host {
        case .ipv4(let address): address.description
        case .ipv6(let address): address.description
        case .ipvFuture(let literal): "[\(literal)]"
        case .registeredName(let name): name
        }
    }

    public static func name(ofHost field: String) -> String {
        if field.hasPrefix("[") {
            return String(field.prefix { $0 != "]" }) + "]"
        }
        return field.prefix { $0 != ":" }.lowercased()
    }

    static let robots = IETF.RFC.`9110`.Field.Name(unchecked: Google.RobotsMetaTag.header)

    static let noindex = Google.RobotsMetaTag([.noindex]).description

    static let unindexed = IETF.RFC.`9110`.Field(name: robots, value: IETF.RFC.`9110`.Field.Value(unchecked: noindex))

    public static func isListable(_ type: IETF.RFC.`9110`.MediaType) -> Bool {
        [IETF.RFC.`9110`.MediaType.html, .json].contains { $0.type == type.type && $0.subtype == type.subtype }
    }

    static func isListable(_ value: IETF.RFC.`9110`.Field.Value) -> Bool {
        if value == html.value || value == json.value { return true }
        if value == text.value { return false }
        return IETF.RFC.`9110`.MediaType(parsing: value.text).map(isListable) ?? false
    }

    static func forbidsIndex(_ directives: String) -> Bool {
        var rest = Substring(directives)
        while !rest.isEmpty {
            if rest.prefix(while: { $0 != "," }).drop(while: { $0 == " " }) == "noindex" { return true }
            rest = rest.drop { $0 != "," }.dropFirst()
        }
        return false
    }
}

extension HTTP.Server {
    static let html = content(.html.utf8)

    static let json = content(.json.utf8)

    static let text = content(.plain.utf8)

    static let unstored = IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store"))

    static let lasting = caching {
        $0.isPublic = true
        $0.maxAge = 31_536_000
        $0.immutable = true
    }

    static let personal = caching { $0.noStore = true }

    static func content(_ type: IETF.RFC.`9110`.MediaType) -> IETF.RFC.`9110`.Field {
        IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: type.description))
    }

    static func caching(_ control: IETF.RFC.`9111`.Cache.Control) -> IETF.RFC.`9110`.Field {
        var serialized: [Byte] = []
        IETF.RFC.`9111`.Cache.Control.coder.serialize(control, into: &serialized)
        return IETF.RFC.`9110`.Field(
            name: .cacheControl,
            value: IETF.RFC.`9110`.Field.Value(unchecked: String(decoding: serialized.lazy.map(\.bitPattern), as: UTF8.self))
        )
    }

    private static func caching(_ set: (inout IETF.RFC.`9111`.Cache.Control) -> Void) -> IETF.RFC.`9110`.Field {
        var control = IETF.RFC.`9111`.Cache.Control()
        set(&control)
        return caching(control)
    }
}
