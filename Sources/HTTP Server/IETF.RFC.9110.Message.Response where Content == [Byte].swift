public import Byte
import Cardinal
public import HTTP
import IANA_Media_Types
import IETF_RFC_1952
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
            response.headers.first(.contentType)
            .flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }?.isTextual ?? false
        let accepted =
            request.headers.first(.acceptEncoding).map {
                IETF.RFC.`9110`.Negotiation.EncodingPreference.best(
                    of: [.gzip, .identity],
                    accepting: IETF.RFC.`9110`.Negotiation.EncodingPreference.parse($0.description)
                ) == .gzip
            } ?? false
        let selection = HTTP.Server.Delivery.selection(of: request, from: response.status, length: body.count)
        let gzipped = selection == nil && textual && body.count >= HTTP.Server.Delivery.smallest && accepted

        var headers = response.headers
        let named = headers[.vary].flatMap { $0.description.split(separator: ",").map { String($0).filter { $0 != " " } } }
        let varied = named + (textual ? ["Accept-Encoding"] : [])
        headers.remove(.vary)
        if gzipped {
            headers.append(IETF.RFC.`9110`.Field(name: .contentEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "gzip")))
        }

        let written = headers.first(.cacheControl).map {
            var input = ArraySlice([Byte](utf8: $0.description))
            return IETF.RFC.`9111`.Cache.Control.coder.parse(&input)
        }
        headers.remove(.cacheControl)
        var control = written ?? IETF.RFC.`9111`.Cache.Control()
        var outcome: IETF.RFC.`9110`.Precondition.Outcome
        var sent: [Byte]
        if control.noStore {
            outcome = request.headers.first(.ifRange) == nil ? .proceed : .ignoringRange
            sent = gzipped ? IETF.RFC.`1952`.compress(body, level: .best) : body
        } else {
            let given = tag(body)
            let tag = gzipped ? IETF.RFC.`9110`.Representation.Validator.EntityTag(value: given.value + "-gzip", isWeak: given.isWeak) : given
            if written == nil {
                control.noCache = true
            }
            headers.append(IETF.RFC.`9110`.Field(name: .etag, value: IETF.RFC.`9110`.Field.Value(unchecked: tag.headerValue)))
            var asked = request
            if request.method != .get, request.method != .head {
                asked.headers.remove(.ifMatch)
            }
            outcome = response.status == .ok ? IETF.RFC.`9110`.Precondition.evaluate(asked, against: .init(entityTag: tag)) : .proceed
            if outcome == .failed {
                headers.remove(.contentEncoding)
            }
            sent = outcome == .notModified || outcome == .failed ? [] : gzipped ? HTTP.Server.Delivery.gzipped(body, tag: tag.headerValue) : body
        }
        var partial: IETF.RFC.`9110`.Status?
        if outcome == .proceed, let selection {
            headers.append(IETF.RFC.`9110`.Field(name: .contentRange, value: IETF.RFC.`9110`.Field.Value(contentRange: selection)))
            let first = selection.positions.map { Int(clamping: $0.lowerBound) }
            let last = selection.positions.map { Int(clamping: $0.upperBound) }
            if let first, let last, first <= last, last < body.count {
                sent = [Byte](body[first...last])
                partial = .partialContent
            } else {
                sent = []
                partial = .rangeNotSatisfiable
                control = IETF.RFC.`9111`.Cache.Control()
                control.noStore = true
            }
        }
        var serialized: [Byte] = []
        IETF.RFC.`9111`.Cache.Control.coder.serialize(control, into: &serialized)
        headers.append(IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: String(decoding: serialized.lazy.map(\.bitPattern), as: UTF8.self))))
        if !varied.isEmpty {
            headers.append(IETF.RFC.`9110`.Field(name: .vary, value: IETF.RFC.`9110`.Field.Value(unchecked: IETF.RFC.`9110`.Negotiation.Vary(fieldNames: varied).headerValue)))
        }
        let status: IETF.RFC.`9110`.Status =
            switch outcome {
            case .proceed, .ignoringRange: partial ?? response.status
            case .notModified: .notModified
            case .failed: .preconditionFailed
            }
        self.init(
            status: status,
            reason: status == response.status ? response.reason : nil,
            headers: headers,
            content: sent,
            trailers: response.trailers
        )
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {

    public init(status: IETF.RFC.`9110`.Status, type: IETF.RFC.`9110`.MediaType, content: [Byte] = []) {
        self.init(status: status, field: HTTP.Server.content(type), content: content)
    }

    init(status: IETF.RFC.`9110`.Status, field: IETF.RFC.`9110`.Field, content: [Byte]) {
        self.init(status: status, headers: [field], content: content)
    }

    public init(text: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(status: status, field: HTTP.Server.text, content: [Byte](utf8: text))
    }

    public init(redirect location: String) {
        self.init(status: .seeOther, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }

    public init(moved location: String) {
        self.init(status: .permanentRedirect, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }

    public init?<Asked>(unslashing request: IETF.RFC.`9110`.Message.Request<Asked>) {
        guard request.method == .get || request.method == .head, let reference = request.target.reference else { return nil }
        let mark = reference.firstIndex(of: "?") ?? reference.endIndex
        var path = reference[..<mark]
        guard path.hasPrefix("/"), path.count > 1, path.hasSuffix("/") else { return nil }
        while path.last == "/" { path.removeLast() }
        self.init(moved: "/" + path.drop { $0 == "/" || $0 == "\\" } + reference[mark...])
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    public mutating func secure(_ security: HTTP.Server.Security) {
        for field in security.fields {
            headers.remove(field.name)
            headers.append(field)
        }
    }

    public var isIndexed: Bool {
        !headers.contains { $0.name == HTTP.Server.robots && HTTP.Server.forbidsIndex($0.value.text) }
    }

    public mutating func unindex() {
        guard isIndexed, let field = headers.first(where: { $0.name == .contentType }),
            HTTP.Server.isListable(field.value)
        else { return }
        headers.append(HTTP.Server.unindexed)
    }

    public mutating func index() {
        headers.remove(HTTP.Server.robots)
    }

    public mutating func personalize() {
        guard !headers.contains(where: { $0.name == .cacheControl }) else { return }
        cache(field: HTTP.Server.personal)
    }

    public mutating func last() {
        cache(field: HTTP.Server.lasting)
    }

    public mutating func cache(_ control: IETF.RFC.`9111`.Cache.Control) {
        cache(field: HTTP.Server.caching(control))
    }

    mutating func cache(field: IETF.RFC.`9110`.Field) {
        headers.remove(.cacheControl)
        headers.append(field)
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    public init(html: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            field: HTTP.Server.html,
            content: [Byte](utf8: html)
        )
    }

    public init(json: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            field: HTTP.Server.json,
            content: [Byte](utf8: json)
        )
    }

    public func unstored() -> Self {
        Self(
            status: status,
            reason: reason,
            headers: replacing(.cacheControl, with: HTTP.Server.unstored),
            content: content,
            trailers: trailers
        )
    }

    public func unindexed() -> Self {
        Self(
            status: status,
            reason: reason,
            headers: replacing(HTTP.Server.robots, with: HTTP.Server.unindexed),
            content: content,
            trailers: trailers
        )
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    func replacing(_ name: IETF.RFC.`9110`.Field.Name, with field: IETF.RFC.`9110`.Field) -> IETF.RFC.`9110`.Message.Headers {
        var fields: [IETF.RFC.`9110`.Field] = []
        fields.reserveCapacity(headers.count + 1)
        for kept in headers where kept.name != name {
            fields.append(kept)
        }
        fields.append(field)
        return IETF.RFC.`9110`.Message.Headers(fields)
    }
}
