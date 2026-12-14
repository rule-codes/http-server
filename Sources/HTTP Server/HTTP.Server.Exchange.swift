public import Byte
public import HTTP
import IETF_RFC_9110
import IETF_RFC_9112

extension HTTP.Server {
    public struct Exchange: Sendable, Equatable {
        public var request: IETF.RFC.`9110`.Message.Request<[Byte]>

        public var response: IETF.RFC.`9110`.Message.Response<[Byte]>

        public init(
            request: IETF.RFC.`9110`.Message.Request<[Byte]>,
            response: IETF.RFC.`9110`.Message.Response<[Byte]>
        ) {
            self.request = request
            self.response = response
        }
    }
}

extension HTTP.Server.Exchange {
    public init(
        _ request: IETF.RFC.`9110`.Message.Request<[Byte]>,
        answering site: (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
    ) async {
        self.init(request: request, response: await site(request))
    }

    public init(_ exchange: Self, redacting redaction: Redaction) {
        self.init(
            request: IETF.RFC.`9110`.Message.Request(
                method: exchange.request.method,
                target: exchange.request.target,
                headers: redaction.redacted(exchange.request.headers),
                content: exchange.request.content,
                trailers: exchange.request.trailers
            ),
            response: IETF.RFC.`9110`.Message.Response(
                status: exchange.response.status,
                reason: exchange.response.reason,
                headers: redaction.redacted(exchange.response.headers),
                content: exchange.response.content,
                trailers: exchange.response.trailers
            )
        )
    }
}

extension HTTP.Server.Exchange: CustomStringConvertible {
    public var description: String {
        let request: String
        do throws(IETF.RFC.`9112`.Request.Target.Error) {
            request = Self.text(of: try IETF.RFC.`9112`.Message.Request(Self.framed(self.request)))
        } catch {
            request = "\(self.request.method) \(self.request.target): \(error)"
        }
        var response = IETF.RFC.`9112`.Message.Response(self.response)
        response.reason = response.reason ?? IETF.RFC.`9110`.Status.Reason(response.status)
        response.headers = Self.ordered(response.headers)
        return request + "\n\n" + Self.text(of: response, answering: self.request.method)
    }
}

extension HTTP.Server.Exchange {
    public static func ordered(_ headers: IETF.RFC.`9110`.Message.Headers) -> IETF.RFC.`9110`.Message.Headers {
        IETF.RFC.`9110`.Message.Headers(
            headers.enumerated()
                .sorted { ($0.element.name.description.lowercased(), $0.offset) < ($1.element.name.description.lowercased(), $1.offset) }
                .map(\.element)
        )
    }

    static func framed(_ request: IETF.RFC.`9110`.Message.Request<[Byte]>) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        var request = request
        let content = request.content ?? []
        if !content.isEmpty, request.headers[.contentLength].isEmpty, request.headers[.transferEncoding].isEmpty {
            request.headers.append(
                IETF.RFC.`9110`.Field(name: .contentLength, value: IETF.RFC.`9110`.Field.Value(unchecked: "\(content.count)"))
            )
        }
        request.headers = ordered(request.headers)
        return request
    }

    static func text(of request: IETF.RFC.`9112`.Message.Request<[Byte]>) -> String {
        var bytes: [Byte] = []
        do throws(IETF.RFC.`9112`.Request.Head.Error) {
            try request.serialize(into: &bytes)
        } catch {
            return "\(request.method) \(request.target): \(error)"
        }
        return text(of: bytes)
    }

    static func text(of response: IETF.RFC.`9112`.Message.Response<[Byte]>, answering method: IETF.RFC.`9110`.Method) -> String {
        var bytes: [Byte] = []
        do throws(IETF.RFC.`9112`.Response.Head.Error) {
            try response.serialize(answering: method, into: &bytes)
        } catch {
            return "\(response.status.code): \(error)"
        }
        return text(of: bytes)
    }

    static func text(of message: [Byte]) -> String {
        let end = Self.end(of: message)
        let head = String(decoding: message[..<end].map(\.bitPattern), as: UTF8.self)
            .split(separator: "\r\n", omittingEmptySubsequences: false)
            .dropLast(2)
            .joined(separator: "\n")
        let body = message[end...]
        guard !body.isEmpty else { return head }
        guard let text = String(validating: body.map(\.bitPattern), as: UTF8.self) else {
            return head + "\n\n(\(body.count) octets)"
        }
        return head + "\n\n" + text
    }

    static func end(of message: [Byte]) -> Int {
        let blank: [UInt8] = [0x0D, 0x0A, 0x0D, 0x0A]
        var index = 0
        while index + blank.count <= message.count {
            if message[index..<(index + blank.count)].map(\.bitPattern) == blank { return index + blank.count }
            index += 1
        }
        return message.count
    }
}
