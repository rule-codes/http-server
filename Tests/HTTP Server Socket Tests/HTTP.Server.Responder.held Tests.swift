#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Stream
    import Testing

    private func note(_ text: String) -> IETF.RFC.`9110`.Field {
        IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Note"), value: IETF.RFC.`9110`.Field.Value(unchecked: text))
    }

    @Suite struct `HTTP.Server.Responder.held Tests` {
        static let texts = ["kept\r\nX-Other: marked", "kept\nX-Other: marked", "kept\rX-Other: marked", "kept\u{0}X-Other: marked"]

        private func expectRefusal(_ answer: String, _ events: Events) {
            #expect(answer.hasPrefix("HTTP/1.1 500"))
            #expect(!answer.contains("marked"))
            #expect(events.all.contains(.refused(method: "GET", path: "/")))
            #expect(!events.all.description.contains("marked"))
        }

        @Test(arguments: texts)
        func `an answer whose field holds CR, LF or NUL becomes a 500 and the connection stays open`(_ text: String) async throws {
            let events = Events()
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
            let socket = try #require(Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            expectRefusal(await socket.read(until: "\r\n\r\n"), events)
            socket.send("GET /next HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            #expect(await socket.read(until: "hello").hasPrefix("HTTP/1.1 200"))
        }

        @Test(arguments: texts)
        func `an answer whose reason phrase holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, reason: IETF.RFC.`9110`.Status.Reason([Byte](utf8: text)))
                }
            )
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let socket = try #require(Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `an answer whose trailer holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = Events()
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
            let socket = try #require(Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `a streamed answer whose field holds CR, LF or NUL becomes a 500 without a chunk`(_ text: String) async throws {
            let events = Events()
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
            let socket = try #require(Client(port: port))
            defer { socket.close() }
            socket.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            expectRefusal(await socket.read(until: "marked"), events)
        }

        @Test(arguments: texts)
        func `a switch whose field holds CR, LF or NUL becomes a 500`(_ text: String) async throws {
            let events = Events()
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
            let socket = try #require(Client(port: port))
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
    }
#endif
