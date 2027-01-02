#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Async_Shutdown
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Stream
    import Standard_Library_Extensions_Test_Support
    import Testing

    private func note(_ text: String) -> IETF.RFC.`9110`.Field {
        IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Note"), value: IETF.RFC.`9110`.Field.Value(unchecked: text))
    }

    @Suite struct `HTTP.Server.Responder.held Tests` {
        static let texts = ["kept\r\nX-Other: marked", "kept\nX-Other: marked", "kept\rX-Other: marked", "kept\u{0}X-Other: marked"]

        private func expectRefusal(_ answer: String, _ events: HTTP.Server.Event.Log) {
            #expect(answer.hasPrefix("HTTP/1.1 500"))
            #expect(!answer.contains("marked"))
            #expect(events.all.contains(.unwritable(method: "GET", path: "/")))
            #expect(!events.all.description.contains("marked"))
        }

        @Test(arguments: texts)
        func `an answer whose field holds CR, LF or NUL becomes a 500 and the connection stays open`(_ text: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { request in
                    var response = plain("hello")
                    if request.target.reference == "/" { response.headers.append(note(text)) }
                    return response
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            expectRefusal(await socket.read(until: "\r\n\r\n"), events)
            socket.send("GET /next HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            #expect(await socket.read(until: "hello").hasPrefix("HTTP/1.1 200"))
        }

        @Test(arguments: texts)
        func `an answer whose reason phrase holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, reason: IETF.RFC.`9110`.Status.Reason([Byte](utf8: text)))
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `an answer whose trailer holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    IETF.RFC.`9110`.Message.Response(
                        status: .ok,
                        headers: [IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "chunked"))],
                        content: [Byte](utf8: "hello"),
                        trailers: [note(text)]
                    )
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `a streamed answer whose field holds CR, LF or NUL becomes a 500 without a chunk`(_ text: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
                    continuation.yield([Byte](utf8: "marked"))
                    continuation.finish()
                    return .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, headers: [note(text)], content: chunks))
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `a switch whose field holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                switching: { request in
                    do throws(Switch.Refusal) {
                        return .switching(try Switch(upgrading: request, to: "echo", headers: [note(text)], run: echo))
                    } catch {
                        return refused(error)
                    }
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\n")
            expectRefusal(await socket.read(until: "\r\n\r\n"), events)
        }

        private func served(by answer: @escaping @Sendable (String?) -> IETF.RFC.`9110`.Message.Response<[Byte]>) -> Served {
            Served(by: HTTP.Server.Responder(log: { _ in }, answer: { request in answer(request.target.reference) }))
        }

        private static func coded(_ content: [Byte]?) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
            IETF.RFC.`9110`.Message.Response(
                status: .ok,
                headers: [IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "chunked"))],
                content: content
            )
        }

        @Test(arguments: [("hello", "5\r\nhello\r\n0\r\n\r\n"), (nil, "0\r\n\r\n")])
        func `a whole answer in chunks is written as its chunk, if any, and the last one`(content: String?, written: String) async throws {
            var served = served { _ in Self.coded(content.map { [Byte](utf8: $0) }) }
            try await served.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let answer = try await served.read(until: "0\r\n\r\n")
            #expect(answer == "HTTP/1.1 200 \r\nTransfer-Encoding: chunked\r\n\r\n" + written)
            await served.client.close()
            await served.task.value
        }

        @Test
        func `an answer whose length is no number becomes a 500`() async throws {
            var served = served { _ in
                IETF.RFC.`9110`.Message.Response(
                    status: .ok,
                    headers: [IETF.RFC.`9110`.Field(name: .contentLength, value: IETF.RFC.`9110`.Field.Value(unchecked: "four"))],
                    content: [Byte](utf8: "four")
                )
            }
            try await served.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 500"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a 500 in place of an answer keeps an HTTP 1.0 connection that asked for it`() async throws {
            var served = served { reference in
                var response = plain("hello")
                if reference == "/" { response.headers.append(note("kept\r\nX-Other: marked")) }
                return response
            }
            try await served.send("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            let refused = try await served.read(until: "\r\n\r\n")
            #expect(refused.hasPrefix("HTTP/1.1 500"))
            #expect(refused.lowercased().contains("connection: keep-alive\r\n"))
            try await served.send("GET /next HTTP/1.0\r\n\r\n")
            #expect(try await served.read(until: "hello").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a body in chunks that holds no byte is no content`() async throws {
            var served = Served(by: HTTP.Server.Responder(log: { _ in }, answer: { request in plain(request.content == nil ? "none." : "some.") }))
            try await served.send("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n")
            #expect(try await served.read(until: "e.").hasSuffix("none."))
            await served.client.close()
            await served.task.value
        }

        private static let get = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        private static func streaming(_ chunks: AsyncStream<[Byte]>, _ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log()) -> HTTP.Server.Responder {
            HTTP.Server.Responder(log: events.log, answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) })
        }

        @Test
        func `a conversation asked to stop during a streamed answer finishes it and closes cleanly`() async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            let (events, closes) = (HTTP.Server.Event.Log(), Closes())
            var served = Served(by: Self.streaming(chunks, events), counting: closes)
            try await served.send(Self.get)
            _ = try await served.read(until: "\r\n\r\n")
            served.shutdown.request()
            feed.yield([Byte](utf8: "one"))
            feed.finish()
            #expect(try await served.read(until: "\u{0}") == "3\r\none\r\n0\r\n\r\n")
            await served.task.value
            #expect(events.all.contains { if case .answered("GET", "/", 200, _) = $0 { true } else { false } })
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test(.hang)
        func `a server that stops ends an open stream at once, however long its answers may take`() async throws {
            let (chunks, _) = AsyncStream<[Byte]>.makeStream()
            let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(Self.streaming(chunks))
            let running = Task { await listener.run(within: .seconds(3_600)) }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.get)
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 200"))
            running.cancel()
            await running.value
        }

        @Test
        func `the last answer closes the connection`() async throws {
            let closes = Closes()
            var served = Served(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("last.") }), counting: closes)
            try await served.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            await served.task.value
            #expect(try await served.read(until: "\u{0}").hasSuffix("last."))
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a request line past the limit is logged as refused with 414`() async throws {
            let events = HTTP.Server.Event.Log()
            var served = Served(by: HTTP.Server.Responder(log: events.log, answer: { _ in plain("hello") }))
            let long = String(repeating: "a", count: 9_000)
            try await served.send("GET /\(long)?token=secret HTTP/1.1\r\n")
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 414"))
            #expect(events.all == [.refused(status: 414)])
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a cut off answer that reaches nobody names no status`() async throws {
            let events = HTTP.Server.Event.Log()
            let clock = Moved()
            let arrived = Async.Gate()
            var responder = HTTP.Server.Responder(
                deadline: .seconds(10),
                log: events.log,
                answer: { _ in
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return plain("late")
                }
            )
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send("GET /slow HTTP/1.1\r\nHost: localhost\r\n\r\n")
            await arrived.wait()
            await served.client.close()
            await clock.awaits(10)
            await clock.advance(10)
            await served.task.value
            #expect(events.all.count == 1)
            #expect(events.all.contains { if case .cut("GET", "/slow", nil, _) = $0 { true } else { false } })
        }

        @Test
        func `a malformed request is logged as refused, and a head that does not end in time is not`() async throws {
            let events = HTTP.Server.Event.Log()
            let clock = Moved()
            var responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("hello") })
            responder.clock = clock
            var slow = Served(by: responder)
            try await slow.send("GET")
            await clock.awaits(60, times: 2)
            await clock.advance(60)
            #expect(try await slow.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 408"))
            #expect(events.all.isEmpty)
            await slow.client.close()
            await slow.task.value
            var malformed = Served(by: responder)
            try await malformed.send("nonsense\r\n\r\n")
            #expect(try await malformed.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 400"))
            #expect(events.all == [.refused(status: 400)])
            await malformed.client.close()
            await malformed.task.value
        }
    }
#endif
