public import HTTP
import IETF_RFC_6265
public import IETF_RFC_9110

extension HTTP.Server.Exchange {
    public struct Redaction: Sendable {
        public let fields: [IETF.RFC.`9110`.Field.Name]

        public let cookies: [String]

        public init(fields: [IETF.RFC.`9110`.Field.Name] = [], cookies: [String] = []) {
            self.fields = fields
            self.cookies = cookies
        }
    }
}

extension HTTP.Server.Exchange.Redaction {
    public static let placeholder = "<redacted>"

    public static let changing = Self(fields: [.date, .etag, .lastModified])

    public func redacted(_ headers: IETF.RFC.`9110`.Message.Headers) -> IETF.RFC.`9110`.Message.Headers {
        IETF.RFC.`9110`.Message.Headers(headers.map(redacted))
    }

    func redacted(_ field: IETF.RFC.`9110`.Field) -> IETF.RFC.`9110`.Field {
        if fields.contains(field.name) {
            return IETF.RFC.`9110`.Field(name: field.name, value: IETF.RFC.`9110`.Field.Value(unchecked: Self.placeholder))
        }
        guard !cookies.isEmpty else { return field }
        if field.name == .cookie {
            var cookie = IETF.RFC.`6265`.Cookie.parse(skippingInvalidPairs: field.value.text)
            cookie.pairs = cookie.pairs.map(redacted)
            return IETF.RFC.`9110`.Field(name: field.name, value: IETF.RFC.`9110`.Field.Value(unchecked: cookie.headerValue))
        }
        if field.name == .setCookie {
            do throws(IETF.RFC.`6265`.Set.Cookie.Error) {
                var cookie = try IETF.RFC.`6265`.Set.Cookie.parse(field.value.text)
                cookie.pair = redacted(cookie.pair)
                return IETF.RFC.`9110`.Field(name: field.name, value: IETF.RFC.`9110`.Field.Value(unchecked: cookie.headerValue))
            } catch {
                return field
            }
        }
        return field
    }

    func redacted(_ pair: IETF.RFC.`6265`.Cookie.Pair) -> IETF.RFC.`6265`.Cookie.Pair {
        guard cookies.contains(pair.name) else { return pair }
        do throws(IETF.RFC.`6265`.Cookie.Pair.Error) {
            return try IETF.RFC.`6265`.Cookie.Pair(name: pair.name, value: Self.placeholder)
        } catch {
            return pair
        }
    }
}
