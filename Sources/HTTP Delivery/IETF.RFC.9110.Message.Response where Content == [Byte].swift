public import Byte
import HTTP
import HTTP_Gzip
import HTTP_Server
public import RFC_9110
import RFC_9111

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {

    public init<Asked>(
        delivering response: Self,
        to request: IETF.RFC.`9110`.Message.Request<Asked>,
        tag: ([Byte]) -> IETF.RFC.`9110`.Representation.Validator.EntityTag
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
            sent = gzipped ? [Byte](bitPatterns: HTTP.Server.Gzip.compressed(body.map(\.bitPattern))) : body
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
