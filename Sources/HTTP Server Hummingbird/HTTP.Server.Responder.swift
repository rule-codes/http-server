#if Hummingbird
    import Async_Deadline
    public import Byte
    public import HTTP
    import HTTPTypes
    public import HTTP_Server
    public import Hummingbird
    public import RFC_9110

    extension HTTP.Server {
        public struct Responder: Sendable {
            public let limit: @Sendable (IETF.RFC.`9110`.MediaType?) -> Int

            public let deadline: Duration

            public let answer: @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> Answer

            public let log: @Sendable (Event) -> Void

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int,
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.standardError,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> Answer
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.answer = answer
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int,
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.standardError,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
            ) {
                self.init(limit: limit, deadline: deadline, log: log) { request in .whole(await answer(request)) }
            }
        }
    }

    extension HTTP.Server.Responder {
        public static let deadline: Duration = .seconds(30)
    }

    extension HTTP.Server.Responder {
        func receive(_ request: Request) async -> Received {
            var request = request
            var fields: [IETF.RFC.`9110`.Field] = []
            if let authority = request.head.authority {
                fields.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: authority)))
            }
            for field in request.headers {
                do throws(IETF.RFC.`9110`.Field.Error) {
                    fields.append(try IETF.RFC.`9110`.Field(name: field.name.rawName, value: field.value))
                } catch {
                    return Received(answer: .whole(IETF.RFC.`9110`.Message.Response(status: .badRequest)), body: request.body)
                }
            }
            let type = request.headers[.contentType].flatMap { IETF.RFC.`9110`.MediaType(parsing: $0) }
            let content: [Byte]
            // swift-linter:disable:next do throws for typed catch
            // REASON: Request.collectBody(upTo:) throws untyped
            do {
                let buffer = try await request.collectBody(upTo: limit(type))
                content = [Byte](bitPatterns: Array(buffer.readableBytesView))
            } catch {
                return Received(answer: .whole(IETF.RFC.`9110`.Message.Response(status: .contentTooLarge)), body: request.body)
            }
            let answered = await answer(
                IETF.RFC.`9110`.Message.Request(
                    method: IETF.RFC.`9110`.Method(rawValue: request.method.description),
                    target: IETF.RFC.`9110`.Target(unchecked: request.head.path ?? "/"),
                    headers: IETF.RFC.`9110`.Message.Headers(fields),
                    content: content.isEmpty ? nil : content
                )
            )
            return Received(answer: answered, body: request.body)
        }

        struct Received: Sendable {
            let answer: HTTP.Server.Answer
            let body: RequestBody
        }
    }

    extension HTTP.Server.Responder: HTTPResponder {
        public typealias Context = BasicRequestContext

        public func respond(to request: Request, context: BasicRequestContext) async -> Response {
            let clock = ContinuousClock()
            let started = clock.now
            let method = request.method.description
            let path = String((request.head.path ?? "/").prefix { $0 != "?" && $0 != "#" })
            let received = await Async.Deadline.value(within: deadline, otherwise: nil as Received?) {
                await receive(request)
            }
            guard let received else {
                log(.cut(method: method, path: path, after: deadline))
                return Response(status: .serviceUnavailable, headers: [.cacheControl: "no-store"])
            }
            switch received.answer {
            case .whole(let whole):
                log(.answered(method: method, path: path, status: whole.status.code, after: clock.now - started))
                return Response(whole)
            case .streamed(let streamed):
                log(.answered(method: method, path: path, status: streamed.status.code, after: clock.now - started))
                return Response(streamed, reading: received.body)
            }
        }
    }

    extension Response {

        public init(_ response: IETF.RFC.`9110`.Message.Response<[Byte]>) {
            self.init(
                status: HTTPResponse.Status(code: response.status.code),
                headers: HTTPFields(response.headers),
                body: ResponseBody(byteBuffer: ByteBuffer(bytes: (response.content ?? []).map(\.bitPattern)))
            )
        }

        init(_ response: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>, reading body: RequestBody) {
            var headers = HTTPFields(response.headers)
            if headers[.cacheControl] == nil { headers[.cacheControl] = "no-store" }
            if let unbuffered = HTTPField.Name("X-Accel-Buffering") { headers[unbuffered] = "no" }
            let chunks = response.content
            self.init(
                status: HTTPResponse.Status(code: response.status.code),
                headers: headers,
                body: ResponseBody { writer in
                    if let chunks {
                        do {
                            try await body.consumeWithCancellationOnInboundClose { _ in
                                for await chunk in chunks {
                                    try await writer.write(ByteBuffer(bytes: chunk.map(\.bitPattern)))
                                }
                            }
                        } catch is CancellationError {
                            return
                        }
                    }
                    try await writer.finish(nil)
                }
            )
        }
    }

    extension HTTPFields {
        init(_ headers: IETF.RFC.`9110`.Message.Headers) {
            self.init()
            for field in headers {
                guard let name = HTTPField.Name(field.name.description) else { continue }
                append(HTTPField(name: name, value: field.value.description))
            }
        }
    }
#endif
