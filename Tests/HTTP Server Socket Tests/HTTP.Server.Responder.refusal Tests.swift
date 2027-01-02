#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Stream_Test_Support
    import Standard_Library_Extensions_Test_Support
    import Testing

    private let chunkedHead = "POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n"

    private let refused: [(String, Int)] = [
        ("GET /secret HTTP/1.1 \r\nHost: localhost\r\n\r\n", 400),
        ("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: gzip, chunked\r\n\r\n0\r\n\r\n", 501),
        (chunkedHead + "secret\r\n", 400),
        (chunkedHead + " 4\r\nbody\r\n0\r\n\r\n", 400),
        (chunkedHead + "4\nbody\r\n0\r\n\r\n", 400),
        (chunkedHead + "4\r\nbody\n0\r\n\r\n", 400),
        (chunkedHead + "4\r\nbodysecret\r\n0\r\n\r\n", 400),
        (chunkedHead + "0\n\r\n", 400),
        ("GET / HTTP/1.1\r\nHost: localhost\r\nX-Secret: " + String(repeating: "a", count: 70000) + "\r\n\r\n", 400),
    ]

    private func received(from port: Int, sending request: String, closingWrite: Bool = false) async -> (answer: String, ended: Bool) {
        guard let socket = HTTP.Server.Client(port: port) else { return ("", false) }
        defer { socket.close() }
        socket.send(request)
        if closingWrite { socket.finish() }
        let answer = await socket.read(until: "\r\n\r\n")
        return (answer, await socket.ended())
    }

    @Suite(.hang) struct `HTTP.Server.Responder.refusal Tests` {
        @Test(arguments: refused)
        func `a request that the protocol does not allow gets an empty answer with its status and the end of the connection`(request: String, status: Int) async throws {
            let events = HTTP.Server.Event.Log()
            let reached = Async.Gate()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    reached.open()
                    return plain("reached")
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let (answer, ended) = await received(from: try await events.port(), sending: request)
            #expect(answer.hasPrefix("HTTP/1.1 \(status) "))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(answer.lowercased().contains("content-length: 0"))
            #expect(answer.hasSuffix("\r\n\r\n"))
            #expect(!answer.lowercased().contains("secret"))
            #expect(ended)
            #expect(!reached.isOpen)
        }

        @Test
        func `an answer that reads an arriving body gives way to 400 when the body is broken`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                arriving: { request in
                    do {
                        if let body = request.content { for try await _ in body {} }
                    } catch {}
                    return .whole(plain("reached"))
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let (answer, ended) = await received(from: try await events.port(), sending: chunkedHead + "secret\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 400 "))
            #expect(!answer.contains("reached"))
            #expect(ended)
        }

        @Test(
            arguments: [
                "GET / HTTP/1.1\r\nHost: localhost\r\nX-Text: \u{FF}é\r\n\r\n",
                "GET / HTTP/1.1\nHost: localhost\n\n",
                "\r\nGET / HTTP/1.1\r\nHost: localhost\r\n\r\n",
            ]
        )
        func `a request that the protocol allows reaches the answer`(request: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { request in plain("reached \(request.headers[.host].map(\.text))") }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send(request)
            let answer = await socket.read(until: "]")
            #expect(answer.hasPrefix("HTTP/1.1 200 "))
            #expect(answer.hasSuffix("reached [\"localhost\"]"))
        }

        @Test(
            arguments: [
                ("GET / HTTP/1.0\r\n\r\n", 200),
                ("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", 204),
                ("CONNECT localhost:80 HTTP/1.1\r\nHost: localhost\r\n\r\n", 200),
            ]
        )
        func `a streamed answer carries no transfer coding where the protocol forbids one`(request: String, status: Int) async throws {
            let events = HTTP.Server.Event.Log()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            continuation.yield([Byte](utf8: "data"))
            continuation.finish()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .init(status), content: chunks)) }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send(request)
            let answer = await socket.read(until: "\u{0}")
            #expect(answer.hasPrefix("HTTP/1.1 \(status) "))
            #expect(!answer.lowercased().contains("transfer-encoding"))
            #expect(answer.hasSuffix(request.hasSuffix("HTTP/1.0\r\n\r\n") ? "\r\n\r\ndata" : "\r\n\r\n"))
        }

        @Test(
            arguments: [
                ("GET / HTTP/1.0\r\n\r\n", "chunked"),
                ("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n", "chunked"),
            ]
        )
        func `a whole answer to HTTP 1.0 carries no transfer coding`(request: String, coding: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    IETF.RFC.`9110`.Message.Response(
                        status: .ok,
                        headers: [IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: coding))],
                        content: [Byte](utf8: "data")
                    )
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send(request)
            let answer = await socket.read(until: "data")
            #expect(!answer.lowercased().contains("transfer-encoding"))
            #expect(answer.lowercased().contains("content-length: 4"))
        }

        @Test
        func `an answer whose last coding is not chunked closes the connection`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    IETF.RFC.`9110`.Message.Response(
                        status: .ok,
                        headers: [IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "gzip"))],
                        content: [Byte](utf8: "data")
                    )
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let answer = await socket.read(until: "data")
            #expect(answer.lowercased().contains("connection: close"))
            #expect(await socket.ended())
        }

        @Test
        func `a fault of the server gets 500, and a connection that broke gets nothing`() {
            typealias Messages = HTTP.Server.Responder.Messages<Stream.Memory.Reader>
            #expect(HTTP.Server.Responder.refusal(of: Messages.Failure.overrun) == .internalServerError)
            #expect(HTTP.Server.Responder.refusal(of: Messages.Failure.limit) == .badRequest)
            #expect(HTTP.Server.Responder.refusal(of: Messages.Failure.below(.cut)) == nil)
        }
    }
#endif
