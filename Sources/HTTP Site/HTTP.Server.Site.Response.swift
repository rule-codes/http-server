public import Byte
import Google_Robots_Meta_Tag
public import HTTP
public import HTTP_Server
public import RFC_9110
public import RFC_9111

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    /// Sets the security fields, replacing any of the same name the answer already has.
    public mutating func secure(_ security: HTTP.Server.Site.Security) {
        for field in security.fields {
            headers.remove(field.name)
            headers.append(field)
        }
    }

    /// False when the answer carries `X-Robots-Tag: noindex`.
    public var isIndexed: Bool {
        !headers[HTTP.Server.Site.robots].contains { value in
            value.rawValue.split(separator: ",").contains { $0.trimmingPrefix(" ") == "noindex" }
        }
    }

    /// Asks search engines not to index a page or a JSON document. Other answers are left as they are, since only
    /// those two are ever listed.
    public mutating func unindex() {
        guard isIndexed, let type = headers[.contentType].first.flatMap({ IETF.RFC.`9110`.MediaType(parsing: $0.rawValue) }),
            HTTP.Server.Site.isListable(type)
        else { return }
        headers.append(IETF.RFC.`9110`.Field(name: HTTP.Server.Site.robots, value: IETF.RFC.`9110`.Field.Value(unchecked: HTTP.Server.Site.noindex)))
    }

    /// Takes back `unindex()`.
    public mutating func index() {
        headers.remove(HTTP.Server.Site.robots)
    }

    /// An answer for one signed-in person is never stored, unless it already says how it may be stored.
    public mutating func personalize() {
        guard headers[.cacheControl].isEmpty else { return }
        var control = IETF.RFC.`9110`.Cache.Control()
        control.noStore = true
        cache(control)
    }

    /// An answer whose address names its content never changes: it may be kept for a year without asking again.
    public mutating func last() {
        var control = IETF.RFC.`9110`.Cache.Control()
        control.isPublic = true
        control.maxAge = 31_536_000
        control.immutable = true
        cache(control)
    }

    /// Replaces the answer's Cache-Control.
    public mutating func cache(_ control: IETF.RFC.`9110`.Cache.Control) {
        var serialized: [Byte] = []
        IETF.RFC.`9110`.Cache.Control.coder.serialize(control, into: &serialized)
        headers.remove(.cacheControl)
        headers.append(
            IETF.RFC.`9110`.Field(
                name: .cacheControl,
                value: IETF.RFC.`9110`.Field.Value(unchecked: String(decoding: serialized.map(\.bitPattern), as: UTF8.self))
            )
        )
    }
}

extension HTTP.Server.Site {
    static let robots = IETF.RFC.`9110`.Field.Name(unchecked: Google.Robots.Meta.Tag.header)

    static let noindex = Google.Robots.Meta.Tag([.noindex]).description

    /// Pages and JSON documents: the answers a search engine lists.
    public static func isListable(_ type: IETF.RFC.`9110`.MediaType) -> Bool {
        let type = (type.type.lowercased(), type.subtype.lowercased())
        return type == ("text", "html") || type == ("application", "json")
    }
}
