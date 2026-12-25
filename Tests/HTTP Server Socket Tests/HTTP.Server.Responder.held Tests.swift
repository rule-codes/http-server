#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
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
    }
#endif
