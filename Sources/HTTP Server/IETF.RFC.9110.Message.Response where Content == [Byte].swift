public import Byte
public import HTTP
import HTTP_Server_Gzip
public import IETF_RFC_9110
public import IETF_RFC_9111

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {

    public init<Asked>(
        delivering response: Self,
        to request: IETF.RFC.`9110`.Message.Request<Asked>,
        tag: ([Byte]) -> IETF.RFC.`9110`.Representation.Validator.EntityTag = HTTP.Server.Delivery.tag
    ) {
        let body = response.content ?? []
        let textual =
            response.headers[.contentType].first
            .flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.description) }?.isTextual ?? false
        let accepted =
            request.headers[.acceptEncoding].first.map {
                IETF.RFC.`9110`.Negotiation.EncodingPreference.best(
                    of: [.gzip, .identity],
                    accepting: IETF.RFC.`9110`.Negotiation.EncodingPreference.parse($0.description)
                ) == .gzip
            } ?? false
        let gzipped = textual && body.count >= HTTP.Server.Delivery.smallest && accepted

        var headers = response.headers
        let named = headers[.vary].flatMap { $0.description.split(separator: ",").map { String($0).filter { $0 != " " } } }
        let varied = named + (textual ? ["Accept-Encoding"] : [])
        headers.remove(.vary)
        if gzipped {
            headers.append(IETF.RFC.`9110`.Field(name: .contentEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "gzip")))
        }

        let written = headers[.cacheControl].first.map {
            var input = [Byte](utf8: $0.description)[...]
            return IETF.RFC.`9110`.Cache.Control.coder.parse(&input)
        }
        headers.remove(.cacheControl)
        var control = written ?? IETF.RFC.`9110`.Cache.Control()
        let unchanged: Bool
        let sent: [Byte]
        if control.noStore {
            unchanged = false
            sent = gzipped ? [Byte](bitPatterns: Gzip.compressed(body.map(\.bitPattern))) : body
        } else {
            let given = tag(body)
            let tag = gzipped ? IETF.RFC.`9110`.Representation.Validator.EntityTag(value: given.value + "-gzip", isWeak: given.isWeak) : given
            if written == nil {
                control.noCache = true
            }
            headers.append(IETF.RFC.`9110`.Field(name: .etag, value: IETF.RFC.`9110`.Field.Value(unchecked: tag.headerValue)))
            let held =
                request.headers[.ifNoneMatch].first
                .flatMap { IETF.RFC.`9110`.Precondition.parseIfNoneMatch($0.description) }
                .map { !$0.evaluate(currentETag: tag, lastModified: nil) } ?? false
            unchanged = response.status == .ok && held
            sent = unchanged ? [] : gzipped ? HTTP.Server.Delivery.gzipped(body, tag: tag.headerValue) : body
        }
        var serialized: [Byte] = []
        IETF.RFC.`9110`.Cache.Control.coder.serialize(control, into: &serialized)
        headers.append(IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: String(decoding: serialized.map(\.bitPattern), as: UTF8.self))))
        if !varied.isEmpty {
            headers.append(IETF.RFC.`9110`.Field(name: .vary, value: IETF.RFC.`9110`.Field.Value(unchecked: IETF.RFC.`9110`.Negotiation.Vary(fieldNames: varied).headerValue)))
        }
        self.init(
            status: unchanged ? .notModified : response.status,
            reason: unchanged ? nil : response.reason,
            headers: headers,
            content: sent,
            trailers: response.trailers
        )
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {

    public init(status: IETF.RFC.`9110`.Status, type: IETF.RFC.`9110`.MediaType, content: [Byte] = []) {
        self.init(
            status: status,
            headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: type.value))],
            content: content
        )
    }

    public init(text: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(status: status, type: IETF.RFC.`9110`.MediaType("text", "plain", parameters: ["charset": "utf-8"]), content: [Byte](utf8: text))
    }

    public init(redirect location: String) {
        self.init(status: .seeOther, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }

    public init(moved location: String) {
        self.init(status: .permanentRedirect, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    /// Sets the security fields, replacing any of the same name the answer already has.
    public mutating func secure(_ security: HTTP.Server.Security) {
        for field in security.fields {
            headers.remove(field.name)
            headers.append(field)
        }
    }

    /// False when the answer carries `X-Robots-Tag: noindex`.
    public var isIndexed: Bool {
        !headers[HTTP.Server.robots].contains { value in
            value.text.split(separator: ",").contains { $0.trimmingPrefix(" ") == "noindex" }
        }
    }

    /// Asks search engines not to index a page or a JSON document. Other answers are left as they are, since only
    /// those two are ever listed.
    public mutating func unindex() {
        guard isIndexed, let type = headers[.contentType].first.flatMap({ IETF.RFC.`9110`.MediaType(parsing: $0.text) }),
            HTTP.Server.isListable(type)
        else { return }
        headers.append(IETF.RFC.`9110`.Field(name: HTTP.Server.robots, value: IETF.RFC.`9110`.Field.Value(unchecked: HTTP.Server.noindex)))
    }

    /// Takes back `unindex()`.
    public mutating func index() {
        headers.remove(HTTP.Server.robots)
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
