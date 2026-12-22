#if Hummingbird
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Hummingbird
    import IETF_RFC_3986
    import IETF_RFC_9110
    import ServiceLifecycleTestKit
    import Synchronization
    import Testing

    final class Events: Sendable {
        // SAFETY: a Mutex, not an actor: it guards only short appends and reads of this record, none across an await; no atomic holds a collection.
        let kept = Mutex<[HTTP.Server.Event]>([])

        var all: [HTTP.Server.Event] { kept.withLock { $0 } }

        func log(_ event: HTTP.Server.Event) {
            kept.withLock { $0.append(event) }
        }

        func port() async throws(Unstarted) -> Int {
            for _ in 0..<500 {
                for case .started(_, let port) in all { return port }
                do {
                    try await Task.sleep(for: .milliseconds(10))
                } catch {
                    throw Unstarted()
                }
            }
            throw Unstarted()
        }

        struct Unstarted: Swift.Error {}
    }

    func plain(_ text: String) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
        IETF.RFC.`9110`.Message.Response(
            status: .ok,
            headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: "text/plain"))],
            content: [Byte](utf8: text)
        )
    }

    @Suite struct `Serve Tests` {
        @Test(.timeLimit(.minutes(1)))
        func `a HEAD request gets the head with the length of the body and no body`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("hello") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Socket(port: port))
            socket.send("HEAD / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "hello")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.lowercased().contains("content-length: 5"))
            #expect(answer.hasSuffix("\r\n\r\n"))
        }

        @Test(.timeLimit(.minutes(1)))
        func `serve listens on the port it reports, answers, logs the path without its query, and stops when cancelled`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { request in plain("hello \(request.target.reference ?? "")") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            let port = try await events.port()
            let socket = try #require(Socket(port: port))
            socket.send("GET /apps?token=secret HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "hello /apps?token=secret")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(events.all.contains { if case .answered("GET", "/apps", 200, _) = $0 { true } else { false } })
            #expect(!events.all.description.contains("secret"))
            server.cancel()
            try await server.value
            #expect(events.all.last == .stopped)
        }

        @Test(.timeLimit(.minutes(1)))
        func `a port another server holds is refused as unbound`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("first") })
            let first = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { first.cancel() }
            let port = try await events.port()
            let local = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
            let second = HTTP.Server.Responder(limit: { _ in 64 }, log: { _ in }, answer: { _ in plain("second") })
            do throws(HTTP.Server.Responder.Error) {
                try await second.serve(host: local, port: .init(UInt16(port)))
                Issue.record("a second server listened on a held port")
            } catch {
                guard case .unbound(_, port, _) = error else {
                    Issue.record("expected unbound, got \(error)")
                    return
                }
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `work beside a server is cancelled and awaited when the server stops on its own`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("first") })
            let first = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { first.cancel() }
            let port = try await events.port()
            let ended = Async.Gate()
            let local = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
            let second = HTTP.Server.Responder(limit: { _ in 64 }, log: { _ in }, answer: { _ in plain("second") })
            do throws(HTTP.Server.Responder.Error) {
                try await second.serve(
                    host: local,
                    port: .init(UInt16(port)),
                    beside: [
                        {
                            while !Task.isCancelled {
                                do { try await Task.sleep(for: .seconds(3_600)) } catch { break }
                            }
                            ended.open()
                        }
                    ]
                )
                Issue.record("a second server listened on a held port")
            } catch {
                #expect(ended.isOpen)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `an answer over the time limit is cut off with 503 and logged`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                deadline: .milliseconds(200),
                log: events.log,
                answer: { _ in
                    do {
                        try await Task.sleep(for: .seconds(60))
                    } catch {}
                    return plain("late")
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Socket(port: port))
            let clock = ContinuousClock()
            let started = clock.now
            socket.send("GET /slow HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "\r\n\r\n")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 503"))
            #expect(clock.now - started < .seconds(5))
            #expect(events.all.contains { if case .cut("GET", "/slow", _) = $0 { true } else { false } })
        }

        @Test(.timeLimit(.minutes(1)))
        func `a streamed answer is written chunk by chunk, unbuffered, and outlives the time limit`() async throws {
            let events = Events()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                deadline: .milliseconds(200),
                log: events.log,
                answer: { _ in
                    .streamed(
                        IETF.RFC.`9110`.Message.Response(
                            status: .ok,
                            headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: "text/event-stream"))],
                            content: chunks
                        )
                    )
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Socket(port: port))
            socket.send("POST /events HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n")
            continuation.yield([Byte](utf8: "data: one\n\n"))
            let first = await socket.read(until: "data: one")
            #expect(first.hasPrefix("HTTP/1.1 200"))
            let head = first.lowercased()
            #expect(head.contains("x-accel-buffering: no"))
            #expect(head.contains("cache-control: no-store"))
            #expect(head.contains("content-type: text/event-stream"))
            try await Task.sleep(for: .milliseconds(400))
            continuation.yield([Byte](utf8: "data: two\n\n"))
            continuation.finish()
            let rest = await socket.read(until: "data: two")
            socket.close()
            #expect(rest.contains("data: two"))
            #expect(!events.all.contains { if case .cut = $0 { true } else { false } })
        }

        @Test(.timeLimit(.minutes(1)))
        func `a graceful shutdown ends an open stream, so the server stops`() async throws {
            try await testGracefulShutdown { trigger in
                let events = Events()
                let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
                let responder = HTTP.Server.Responder(
                    limit: { _ in 64 },
                    log: events.log,
                    answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
                )
                let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
                defer {
                    continuation.finish()
                    server.cancel()
                }
                let port = try await events.port()
                let socket = try #require(Socket(port: port))
                socket.send("GET /events HTTP/1.1\r\nHost: localhost\r\n\r\n")
                continuation.yield([Byte](utf8: "data: hello\n\n"))
                _ = await socket.read(until: "data: hello")
                trigger.triggerGracefulShutdown()
                let clock = ContinuousClock()
                let started = clock.now
                while events.all.last != .stopped, clock.now - started < .seconds(5) {
                    try await Task.sleep(for: .milliseconds(20))
                }
                socket.close()
                #expect(events.all.last == .stopped)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a client that leaves an idle stream ends it`() async throws {
            let events = Events()
            let ended = Async.Gate()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            continuation.onTermination = { _ in ended.open() }
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks))
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Socket(port: port))
            socket.send("GET /events HTTP/1.1\r\nHost: localhost\r\n\r\n")
            continuation.yield([Byte](utf8: "data: hello\n\n"))
            _ = await socket.read(until: "data: hello")
            socket.close()
            let clock = ContinuousClock()
            let started = clock.now
            while !ended.isOpen, clock.now - started < .seconds(5) {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(ended.isOpen)
        }
    }
#endif
