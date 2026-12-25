#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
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

        func holds(_ matches: (HTTP.Server.Event) -> Bool) async -> Bool {
            for _ in 0..<1_000 {
                if all.contains(where: matches) { return true }
                do {
                    try await Task.sleep(for: .milliseconds(10))
                } catch {
                    return false
                }
            }
            return false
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

    @Suite(.timeLimit(.minutes(1))) struct `Serve Tests` {
        @Test
        func `serve listens on the port it reports, answers, logs the path without its query, and stops when cancelled`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { request in plain("hello \(request.target.reference ?? "")") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET /apps?token=secret HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "hello /apps?token=secret")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(await events.holds { if case .answered("GET", "/apps", 200, _) = $0 { true } else { false } })
            #expect(!events.all.description.contains("secret"))
            server.cancel()
            try await server.value
            #expect(events.all.last == .stopped)
        }

        @Test
        func `a HEAD request gets the head with the length of the body and no body`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("hello") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("HEAD / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "hello")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.lowercased().contains("content-length: 5"))
            #expect(answer.hasSuffix("\r\n\r\n"))
        }

        @Test
        func `a HEAD request for a streamed answer gets the head and no chunk`() async throws {
            let events = Events()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            continuation.yield([Byte](utf8: "data: one"))
            continuation.finish()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("HEAD /events HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "data: one")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.hasSuffix("\r\n\r\n"))
            #expect(!answer.contains("data: one"))
        }

        @Test(
            arguments: [
                ("GET / HTTP/1.1\r\n", 400),
                ("GET / HTTP/1.1\r\nHost: localhost\r\nHost: localhost\r\n", 400),
                ("GET / HTTP/1.1\r\nHost: localhost\r\nHost: example.com\r\n", 400),
                ("GET / HTTP/1.0\r\nHost: localhost\r\nHost: example.com\r\n", 400),
                ("GET / HTTP/1.1\r\nHost: user@localhost\r\n", 400),
                ("GET / HTTP/1.1\r\nHost: local host\r\n", 400),
                ("GET / HTTP/1.1\r\nHost: localhost:http\r\n", 400),
                ("POST / HTTP/1.1\r\nContent-Length: 4\r\n", 400),
                ("GET / HTTP/1.1\r\nHost:\r\n", 200),
                ("GET / HTTP/1.1\r\nHost: [::1]:8080\r\n", 200),
                ("GET / HTTP/1.0\r\n", 200),
            ]
        )
        func `a request is refused with 400 and closed unless its Host field is one that the protocol allows`(head: String, status: Int) async throws {
            let events = Events()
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
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send(head + "\r\n" + (head.hasPrefix("POST") ? "body" : ""))
            let answer = await socket.read(until: status == 200 ? "reached" : "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 \(status)"))
            #expect(reached.isOpen == (status == 200))
            if status == 400 {
                #expect(answer.lowercased().contains("connection: close"))
                #expect(await socket.ended(within: .seconds(5)))
            }
            socket.close()
        }

        @Test
        func `an HTTP/1.0 request without keep-alive gets Connection close and then the end of the connection`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("old") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET / HTTP/1.0\r\n\r\n")
            let answer = await socket.read(until: "old")
            #expect(answer.hasPrefix("HTTP/1.1 200") || answer.hasPrefix("HTTP/1.0 200"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(await socket.ended(within: .seconds(5)))
            socket.close()
        }

        @Test
        func `an HTTP/1.0 request with keep-alive gets Connection keep-alive and the connection stays open`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { _ in plain("old") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            let answer = await socket.read(until: "old")
            #expect(answer.lowercased().contains("connection: keep-alive"))
            #expect(!answer.lowercased().contains("connection: close"))
            #expect(!(await socket.ended(within: .milliseconds(500))))
            socket.send("GET /again HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            let second = await socket.read(until: "old")
            #expect(second.hasPrefix("HTTP/1."))
            socket.close()
        }

        @Test
        func `an address of an unknown version is an unsupported mechanism`() async throws {
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: { _ in }, answer: { _ in plain("never") })
            let host = try IETF.RFC.`3986`.URI.Host("[v1.fe80::a+en1]")
            do throws(HTTP.Server.Responder.Error) {
                try await responder.serve(host: host, port: .init(0))
                Issue.record("a server listened on an address of an unknown version")
            } catch {
                #expect(error == .unsupportedAddressMechanism(versionFlag: "1"))
            }
        }

        @Test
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

        @Test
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

        @Test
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
            let socket = try #require(Client(port: port))
            let clock = ContinuousClock()
            let started = clock.now
            socket.send("GET /slow HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let answer = await socket.read(until: "\r\n\r\n")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 503"))
            #expect(clock.now - started < .seconds(5))
            #expect(await events.holds { if case .cut("GET", "/slow", _) = $0 { true } else { false } })
        }

        @Test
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
            let socket = try #require(Client(port: port))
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

        @Test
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
            let socket = try #require(Client(port: port))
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
        @Test
        func `a request reaches the answer as an RFC 9110 request, with its host, and its answer goes back`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(
                limit: { _ in 8 },
                log: events.log,
                answer: { request in
                    let host = request.headers[.host].first?.text ?? ""
                    return plain("\(request.method.rawValue) \(host) \((request.content ?? []).count)")
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("POST /apps HTTP/1.1\r\nHost: localhost\r\nContent-Length: 4\r\n\r\nfour")
            let answer = await socket.read(until: "POST localhost 4")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.lowercased().contains("content-type: text/plain"))
            #expect(answer.hasSuffix("POST localhost 4"))
        }

        @Test
        func `a body over the limit is refused with 413 and never reaches the answer`() async throws {
            let events = Events()
            let reached = Async.Gate()
            let responder = HTTP.Server.Responder(
                limit: { _ in 8 },
                log: events.log,
                answer: { _ in
                    reached.open()
                    return plain("reached")
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("POST /apps HTTP/1.1\r\nHost: localhost\r\nContent-Length: 21\r\n\r\nmore than eight bytes")
            let answer = await socket.read(until: "\r\n\r\n")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 413"))
            #expect(!reached.isOpen)
        }

        @Test
        func `one connection carries several requests, one after the other`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { request in plain("at \(request.target.reference ?? "")") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET /one HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let first = await socket.read(until: "at /one")
            socket.send("GET /two HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let second = await socket.read(until: "at /two")
            socket.close()
            #expect(first.hasPrefix("HTTP/1.1 200"))
            #expect(second.contains("at /two"))
        }

        @Test
        func `a request that is open when the task is cancelled still gets its whole answer`() async throws {
            let events = Events()
            let arrived = Async.Gate()
            let release = Async.Gate()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in
                    arrived.open()
                    await release.wait()
                    return plain("whole answer")
                }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            let port = try await events.port()
            let idle = try #require(Client(port: port))
            let socket = try #require(Client(port: port))
            socket.send("GET /open HTTP/1.1\r\nHost: localhost\r\n\r\n")
            await arrived.wait()
            server.cancel()
            #expect(await idle.ended(within: .seconds(5)))
            idle.close()
            #expect(events.all.last != .stopped)
            release.open()
            let answer = await socket.read(until: "whole answer")
            try await server.value
            let rest = await socket.read(until: "never sent")
            socket.close()
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.hasSuffix("whole answer"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(rest.isEmpty)
            #expect(await events.holds { if case .answered("GET", "/open", 200, _) = $0 { true } else { false } })
            #expect(events.all.last == .stopped)
        }

        @Test
        func `the server options are asked for by an asterisk, and a body is limited by its media type`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(
                limit: { type in type?.description.hasPrefix("text/plain") == true ? 64 : 0 },
                log: events.log,
                answer: { request in plain("took \((request.content ?? []).count)") }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("OPTIONS * HTTP/1.1\r\nHost: localhost\r\nContent-Type: text/plain\r\nContent-Length: 4\r\n\r\nfour")
            let answer = await socket.read(until: "took 4")
            socket.close()
            #expect(answer.hasSuffix("took 4"))
            #expect(await events.holds { if case .answered("OPTIONS", "/", 200, _) = $0 { true } else { false } })
        }

        @Test
        func `an HTTP/1.0 connection that asked to stay open stays open after a cut answer`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                deadline: .milliseconds(100),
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
            let socket = try #require(Client(port: port))
            socket.send("GET /slow HTTP/1.0\r\nConnection: keep-alive\r\n\r\n")
            let answer = await socket.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 503") || answer.hasPrefix("HTTP/1.0 503"))
            #expect(answer.lowercased().contains("connection: keep-alive"))
            #expect(!(await socket.ended(within: .milliseconds(300))))
            socket.close()
        }

        @Test
        func `what a client sends into an open stream is discarded`() async throws {
            let events = Events()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET /events HTTP/1.1\r\nHost: localhost\r\n\r\n")
            continuation.yield([Byte](utf8: "data: one\n\n"))
            _ = await socket.read(until: "data: one")
            socket.send("GET /ignored HTTP/1.1\r\nHost: localhost\r\n\r\n")
            try await Task.sleep(for: .milliseconds(100))
            continuation.yield([Byte](utf8: "data: two\n\n"))
            let rest = await socket.read(until: "data: two")
            socket.close()
            #expect(rest.contains("data: two"))
            #expect(!rest.contains("HTTP/1.1"))
        }

        @Test
        func `a server that cannot listen says where and why`() async throws {
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: { _ in }, answer: { _ in plain("never") })
            let named = try IETF.RFC.`3986`.URI.Host("localhost")
            do throws(HTTP.Server.Responder.Error) {
                try await responder.serve(host: named, port: .init(80))
                Issue.record("a server listened on a name")
            } catch {
                #expect("\(error)".hasPrefix("could not listen on "))
                #expect("\(error)".hasSuffix("is not an IP address"))
            }
        }

        @Test
        func `the standard log writes an event to standard error as one line`() throws {
            var ends: [Int32] = [0, 0]
            try #require(unsafe pipe(&ends) == 0)
            let kept = dup(2)
            try #require(kept >= 0)
            dup2(ends[1], 2)
            HTTP.Server.Responder.stderr(.started(host: "log.test", port: 4242))
            dup2(kept, 2)
            closing(kept)
            closing(ends[1])
            var written: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = buffer.withUnsafeMutableBytes { unsafe read(ends[0], $0.baseAddress, $0.count) }
                if count <= 0 { break }
                written += buffer[..<count]
            }
            closing(ends[0])
            #expect(String(decoding: written, as: UTF8.self).contains("\(HTTP.Server.Event.started(host: "log.test", port: 4242))\n"))
        }

        @Test
        func `an open stream ends when the task is cancelled, so the server stops`() async throws {
            let events = Events()
            let ended = Async.Gate()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            continuation.onTermination = { _ in ended.open() }
            let responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            let port = try await events.port()
            let socket = try #require(Client(port: port))
            socket.send("GET /events HTTP/1.1\r\nHost: localhost\r\n\r\n")
            continuation.yield([Byte](utf8: "data: hello\n\n"))
            _ = await socket.read(until: "data: hello")
            server.cancel()
            try await server.value
            socket.close()
            #expect(ended.isOpen)
            #expect(events.all.last == .stopped)
        }
    }
#endif
