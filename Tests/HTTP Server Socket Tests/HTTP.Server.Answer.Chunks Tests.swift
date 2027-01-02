#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import Either
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite
    struct `HTTP.Server.Answer.Chunks Tests` {
        enum Broken: Swift.Error {
            case midway
        }

        static func source(_ pieces: [String], failing: Bool = false) -> AsyncThrowingStream<[Byte], any Swift.Error> {
            let (chunks, continuation) = AsyncThrowingStream<[Byte], any Swift.Error>.makeStream()
            for piece in pieces { continuation.yield([Byte](utf8: piece)) }
            continuation.finish(throwing: failing ? Broken.midway : nil)
            return chunks
        }

        static func answered(
            _ request: String,
            until marker: String,
            _ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log(),
            _ answer: @escaping @Sendable () -> IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>
        ) async throws -> String {
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in .streamed(answer()) })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send(request)
            return await socket.read(until: marker)
        }

        static func isCut(_ events: HTTP.Server.Event.Log) -> Bool {
            events.all.contains { if case .cut = $0 { true } else { false } }
        }

        static func field(_ name: String, _ value: String) -> IETF.RFC.`9110`.Field {
            IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: name), value: IETF.RFC.`9110`.Field.Value(unchecked: value))
        }

        @Test
        func `a source that fails closes the connection without the last chunk`() async throws {
            let events = HTTP.Server.Event.Log()
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n", until: "\u{0}", events) {
                IETF.RFC.`9110`.Message.Response(status: .ok, content: Self.source(["one"], failing: true))
            }
            #expect(answer.hasSuffix("\r\n\r\n3\r\none\r\n"))
            #expect(Self.isCut(events))
        }

        @Test
        func `a stated length is sent without chunked coding`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                IETF.RFC.`9110`.Message.Response(status: .ok, headers: [Self.field("Content-Length", "6")], content: Self.source(["one", "two"]))
            }
            #expect(answer.lowercased().contains("content-length: 6"))
            #expect(!answer.lowercased().contains("transfer-encoding"))
            #expect(answer.hasSuffix("\r\n\r\nonetwo"))
        }

        @Test(arguments: [("7", "onetwo"), ("4", "one")])
        func `a source that gives other than its stated length is cut and logged`(stated: String, sent: String) async throws {
            let events = HTTP.Server.Event.Log()
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n", until: "\u{0}", events) {
                IETF.RFC.`9110`.Message.Response(status: .ok, headers: [Self.field("Content-Length", stated)], content: Self.source(["one", "two"]))
            }
            #expect(answer.hasSuffix("\r\n\r\n\(sent)"))
            #expect(Self.isCut(events))
        }

        @Test(arguments: ["six", "", "-6", "99999999999999999999"])
        func `a length that is no number, or is past every count, is refused with 500`(stated: String) async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                IETF.RFC.`9110`.Message.Response(status: .ok, headers: [Self.field("Content-Length", stated)], content: Self.source(["one"]))
            }
            #expect(answer.hasPrefix("HTTP/1.1 500 "))
        }

        @Test
        func `trailers known after the source ends follow the last chunk`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n", until: "Checksum: 6\r\n\r\n") {
                IETF.RFC.`9110`.Message.Response(
                    status: .ok,
                    headers: [Self.field("Trailer", "Stated, Checksum")],
                    content: HTTP.Server.Answer.Chunks(Self.source(["one"]), trailers: { [Self.field("Checksum", "6")] }),
                    trailers: [Self.field("Stated", "yes")]
                )
            }
            #expect(answer.hasSuffix("\r\n\r\n3\r\none\r\n0\r\nStated: yes\r\nChecksum: 6\r\n\r\n"))
        }

        @Test
        func `the connection carries another request after a streamed answer of knowable length`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { request in
                    let target = request.target.reference ?? ""
                    let headers: IETF.RFC.`9110`.Message.Headers = target == "/stated" ? [Self.field("Content-Length", "7")] : []
                    return .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, headers: headers, content: Self.source([target])))
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send("GET /coded HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let first = await socket.read(until: "0\r\n\r\n")
            socket.send("GET /stated HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let second = await socket.read(until: "\r\n\r\n/stated")
            socket.send("HEAD /head HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let third = await socket.read(until: "\r\n\r\n")
            socket.send("GET /last HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let fourth = await socket.read(until: "\u{0}")
            #expect(!first.lowercased().contains("connection: close"))
            #expect(second.hasSuffix("\r\n\r\n/stated"))
            #expect(third.hasPrefix("HTTP/1.1 200"))
            #expect(fourth.lowercased().contains("connection: close"))
            #expect(fourth.hasSuffix("5\r\n/last\r\n0\r\n\r\n"))
        }

        @Test
        func `an HTTP 1.0 reader that asked to stay open stays open after a stated length`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, headers: [Self.field("Content-Length", "3")], content: Self.source(["one"]))) }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            let first = await socket.read(until: "\r\n\r\none")
            #expect(first.lowercased().contains("connection: keep-alive"))
            socket.send("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            #expect(await socket.read(until: "\r\n\r\none").hasPrefix("HTTP/1."))
        }

        @Test
        func `the chunks of an answer are read one after another by the caller too`() async throws {
            var iterator = HTTP.Server.Answer.Chunks(Self.source(["one"])).makeAsyncIterator()
            #expect(try await iterator.next() == [Byte](utf8: "one"))
            #expect(try await iterator.next() == nil)
        }

        @Test
        func `a source that fails throws that it was cut, once, and never ends as if complete`() async throws {
            var iterator = HTTP.Server.Answer.Chunks(Self.source(["one"], failing: true)).makeAsyncIterator()
            #expect(try await iterator.next() == [Byte](utf8: "one"))
            await #expect(throws: HTTP.Server.Answer.Chunks.Error.cut) { try await iterator.next() }
            #expect(try await iterator.next() == nil)
        }

        @Test
        func `an optional source is taken as it is`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                let held: AsyncThrowingStream<[Byte], any Swift.Error>? = Self.source(["one"])
                return IETF.RFC.`9110`.Message.Response(status: .ok, content: held)
            }
            #expect(answer.hasSuffix("\r\n\r\n3\r\none\r\n0\r\n\r\n"))
        }

        @Test
        func `the fields the server adds can be left out`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                IETF.RFC.`9110`.Message.Response(status: .ok, content: HTTP.Server.Answer.Chunks(Self.source(["one"]), adding: []))
            }
            #expect(!answer.lowercased().contains("x-accel-buffering"))
            #expect(!answer.lowercased().contains("cache-control"))
        }

        @Test(.bug("https://github.com/rule-codes/Issues/issues/435"))
        func `the source waits for a slow reader and ends when the reader goes away`() async throws {
            let events = HTTP.Server.Event.Log()
            let ended = Async.Gate()
            let (given, counted) = AsyncStream<Void>.makeStream()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    let pieces = AsyncStream<[Byte]> {
                        counted.yield()
                        return [Byte](utf8: String(repeating: "a", count: 1 << 20))
                    } onCancel: {
                        ended.open()
                    }
                    return .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: pieces))
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            try await Task.sleep(for: .milliseconds(300))
            socket.close()
            server.cancel()
            _ = await server.result
            counted.finish()
            var count = 0
            for await _ in given { count += 1 }
            #expect(count < 64)
        }

        @Test(.hang)
        func `an answer that is a response or a stream goes out as what it is, a stream before it ends`() async throws {
            typealias Response = IETF.RFC.`9110`.Message.Response
            let events = HTTP.Server.Event.Log()
            let (ended, ending) = AsyncStream<Never>.makeStream()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            continuation.onTermination = { _ in ending.finish() }
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { request in
                    let answer: Either<Response<[Byte]>, Response<AsyncStream<[Byte]>>> =
                        request.method == .get
                        ? .right(Response(status: .ok, content: chunks))
                        : .left(Response(status: .created, content: [Byte](utf8: "whole")))
                    return HTTP.Server.Answer(answer)
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let posting = try #require(HTTP.Server.Client(port: port))
            posting.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n")
            let whole = await posting.read(until: "whole").lowercased()
            posting.close()
            #expect(whole.hasPrefix("http/1.1 201") && whole.contains("content-length: 5"))
            let reading = try #require(HTTP.Server.Client(port: port))
            reading.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            continuation.yield([Byte](utf8: "one"))
            let first = await reading.read(until: "one").lowercased()
            #expect(first.contains("transfer-encoding: chunked"))
            reading.close()
            for await _ in ended {}
        }

        @Test
        func `an answer that may have no content states no length`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                IETF.RFC.`9110`.Message.Response(status: .init(204), headers: [Self.field("Content-Length", "3")], content: Self.source(["one"]))
            }
            #expect(answer.hasPrefix("HTTP/1.1 204 "))
            #expect(!answer.lowercased().contains("content-length"))
            #expect(answer.hasSuffix("\r\n\r\n"))
        }

        @Test
        func `a streamed answer that asks to be buffered says once that it is not`() async throws {
            let answer = try await Self.answered("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", until: "\u{0}") {
                IETF.RFC.`9110`.Message.Response(status: .ok, headers: [Self.field("X-Accel-Buffering", "yes")], content: Self.source(["one"]))
            }
            let stated = answer.lowercased().split(separator: "\r\n").filter { $0.hasPrefix("x-accel-buffering") }
            #expect(stated == ["x-accel-buffering: no"])
        }
    }
#endif
