#if Hummingbird
    import Clock_Concurrency
    public import Byte
    public import HTTP
    import IETF_RFC_4007
    import IETF_RFC_4291
    import IETF_RFC_791
    import HTTPTypes
    public import HTTP_Server
    public import Hummingbird
    import Logging
    import NIOCore
    import ServiceLifecycle
    public import IETF_RFC_3986
    public import IETF_RFC_9110
    import Synchronization

    extension HTTP.Server {
        public struct Responder: Sendable {
            public let limit: @Sendable (IETF.RFC.`9110`.MediaType?) -> Int

            public let deadline: Duration

            public let answer: @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> Answer

            public let log: @Sendable (Event) -> Void

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int,
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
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
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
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
                content = [Byte](bitPatterns: buffer.readableBytesView)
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
    }

    extension HTTP.Server.Responder: HTTPResponder {
        public typealias Context = BasicRequestContext

        public func respond(to request: Request, context: BasicRequestContext) async -> Response {
            let clock = ContinuousClock()
            let started = clock.now
            let method = request.method.description
            let path = String((request.head.path ?? "/").prefix { $0 != "?" && $0 != "#" })
            let received =
                (try? await clock.within(deadline) { () async throws(CancellationError) -> Received? in
                    let received = await receive(request)
                    if Task.isCancelled { throw CancellationError() }
                    return received
                }) ?? nil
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
                                for await chunk in Self.ending(chunks) {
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

    extension Response {
        static func ending<Chunks: AsyncSequence<[Byte], Never> & Sendable>(_ chunks: Chunks) -> HTTP.Server.Answer.Chunks {
            chunks.cancelOnGracefulShutdown()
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

    extension HTTP.Server.Responder {
        static func name(of host: IETF.RFC.`3986`.URI.Host) -> String {
            switch host {
            case .ipv4(let address): address.description
            case .ipv6(let scoped): scoped.address.description
            case .registeredName(let name): name
            }
        }

        public func serve(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) async throws(Error) {
            let running = Running()
            var logger = Logger(label: "HTTP Server Hummingbird")
            logger.logLevel = .error
            let application = Application(
                responder: self,
                configuration: ApplicationConfiguration(address: .hostname(Self.name(of: host), port: Int(port.value))),
                onServerRunning: { [log] channel in
                    running.flag.store(true, ordering: .sequentiallyConsistent)
                    log(.started(host: Self.name(of: host), port: channel.localAddress?.port ?? Int(port.value)))
                },
                logger: logger
            )
            // swift-linter:disable:next do throws for typed catch
            // REASON: Application.runService throws untyped
            do {
                try await application.runService()
            } catch {
                if Task.isCancelled, running.flag.load(ordering: .sequentiallyConsistent) {
                    log(.stopped)
                    return
                }
                guard running.flag.load(ordering: .sequentiallyConsistent) else {
                    throw .unbound(host: Self.name(of: host), port: Int(port.value), reason: "\(error)")
                }
                throw .failed("\(error)")
            }
            log(.stopped)
        }

        public func serve(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port, beside work: [@Sendable () async -> Void]) async throws(Error) {
            let ended = await withTaskGroup(of: Void.self) { group -> Result<Void, HTTP.Server.Responder.Error> in
                for each in work { group.addTask { await each() } }
                let ended: Result<Void, HTTP.Server.Responder.Error>
                do throws(HTTP.Server.Responder.Error) {
                    try await serve(host: host, port: port)
                    ended = .success(())
                } catch {
                    ended = .failure(error)
                }
                group.cancelAll()
                return ended
            }
            try ended.get()
        }
    }
#endif
