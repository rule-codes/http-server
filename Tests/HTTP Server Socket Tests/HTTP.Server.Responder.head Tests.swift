#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import Stream
    import Stream_Test_Support
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite(.hang) struct `HTTP.Server.Responder.head Tests` {
        typealias Streamed = IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>

        static let get = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static let next = "GET /next HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static let broken = field("X-Note", "kept\r\nX-Other: marked")

        static func field(_ name: String, _ value: String) -> IETF.RFC.`9110`.Field {
            IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: name), value: IETF.RFC.`9110`.Field.Value(unchecked: value))
        }

        static func chunks(_ pieces: [String]) -> HTTP.Server.Answer.Chunks {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            for piece in pieces { feed.yield([Byte](utf8: piece)) }
            feed.finish()
            return HTTP.Server.Answer.Chunks(chunks)
        }

        static func streaming(_ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log(), _ first: @escaping @Sendable () -> Streamed) -> HTTP.Server.Responder {
            HTTP.Server.Responder(
                log: events.log,
                arriving: { request in request.target.reference == "/next" ? .whole(plain("next.")) : .streamed(first()) }
            )
        }

        static func parroting(
            limit: Int = 64,
            _ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log(),
            waiting: Async.Gate? = nil,
            arrived: Async.Gate = Async.Gate()
        ) -> HTTP.Server.Responder {
            HTTP.Server.Responder(
                limit: { _ in limit },
                log: events.log,
                arrivingSwitching: { request in
                    arrived.open()
                    await waiting?.wait()
                    do throws(Switch.Refusal) {
                        return .switching(try Switch(upgrading: request, to: "echo", conversation: Parrot()))
                    } catch {
                        return refused(error)
                    }
                }
            )
        }

        static func upgrade(length: Int) -> String {
            "POST /echo HTTP/1.1\r\nHost: localhost\r\nConnection: upgrade\r\nUpgrade: echo\r\nContent-Length: \(length)\r\n\r\n"
        }

        @Test
        func `a switch whose content nobody read and is over the limit gets 413`() async throws {
            var served = Served(by: Self.parroting(limit: 4))
            try await served.send(Self.upgrade(length: 9) + "too large")
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a switch whose content does not arrive within the deadline gets 503`() async throws {
            let clock = Moved()
            var responder = Self.parroting()
            responder.deadline = .seconds(10)
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send(Self.upgrade(length: 7) + "half")
            await clock.awaits(10, times: 2)
            await clock.advance(10)
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 503"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a switch for a client that no longer reads ends the connection and is not logged as answered`() async throws {
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let (events, closes) = (HTTP.Server.Event.Log(), Closes())
            var served = Served(by: Self.parroting(events, waiting: release, arrived: arrived), counting: closes)
            try await served.send(HTTP_Server_Socket_Tests::upgrade)
            await arrived.wait()
            await served.client.reader.close()
            release.open()
            await served.task.value
            #expect(events.all.isEmpty)
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a streamed answer without content is an empty one, and the connection goes on`() async throws {
            var served = Served(by: Self.streaming { Streamed(status: .ok, content: nil) })
            try await served.send(Self.get)
            #expect(try await served.read(until: "0\r\n\r\n").hasSuffix("\r\n\r\n0\r\n\r\n"))
            try await served.send(Self.next)
            #expect(try await served.read(until: "next.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a chunk that is not taken within the time of a write cuts the answer`() async throws {
            let clock = Moved()
            let (events, closes) = (HTTP.Server.Event.Log(), Closes())
            var responder = Self.streaming(events) {
                Streamed(status: .ok, content: Self.chunks([String(repeating: "a", count: 4_096)]))
            }
            responder.limits.write = .seconds(5)
            responder.clock = clock
            var served = Served(by: responder, capacity: 1_024, counting: closes)
            try await served.send(Self.get)
            await clock.awaits(5, times: 2)
            await clock.advance(5)
            await served.task.value
            await #expect(throws: Stream.Memory.Failure.cut) { try await served.read(until: "never sent") }
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
            #expect(events.all.last == .cut(method: "GET", path: "/", status: 200, after: .seconds(5)))
        }

        @Test(arguments: [("HEAD", ""), ("POST", "3\r\none\r\n0\r\n\r\n")])
        func `a streamed answer goes out whole and says close while its body is still being read`(method: String, content: String) async throws {
            let clock = Moved()
            let read = Async.Promise<[Byte]?>()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    Task { read.fulfill(await Self.piece(of: request.content)) }
                    await clock.awaits(20)
                    return .streamed(Streamed(status: .ok, content: Self.chunks(["one"])))
                }
            )
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send("\(method) / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\n")
            let answer = try await served.read(until: "\u{0}")
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.lowercased().contains("connection: close\r\n"))
            #expect(answer.hasSuffix("\r\n\r\n" + content))
            await served.task.value
            try await served.send("hello")
            #expect(await read.value() == [Byte](utf8: "hello"))
        }

        @Test
        func `a streamed answer to HEAD leaves the connection open for a small body nobody read`() async throws {
            var served = Served(by: Self.streaming { Streamed(status: .ok, content: Self.chunks(["one"])) })
            try await served.send("HEAD / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\n")
            let head = try await served.read(until: "\r\n\r\n")
            #expect(head.hasSuffix("\r\n\r\n"))
            #expect(!head.lowercased().contains("connection: close"))
            try await served.send("hello" + Self.next)
            #expect(try await served.read(until: "next.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a streamed answer to HEAD ends the connection once the body nobody read is not small`() async throws {
            var served = Served(by: Self.streaming { Streamed(status: .ok, content: Self.chunks(["one"])) })
            try await served.send("HEAD / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n")
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 200"))
            let size = 80 * 1024
            try await served.send("\(String(size, radix: 16))\r\n" + String(repeating: "a", count: size))
            #expect(try await served.ended())
            await served.client.close()
            await served.task.value
        }

        @Test(arguments: [[], ["one"]])
        func `a streamed answer is whole at the last byte it stated, and a request sent then is served after it`(pieces: [String]) async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            let content = pieces.joined()
            for piece in pieces { feed.yield([Byte](utf8: piece)) }
            var served = Served(
                by: Self.streaming { Streamed(status: .ok, headers: [Self.field("Content-Length", "\(content.utf8.count)")], content: .init(chunks)) },
                capacity: 1
            )
            try await served.send(Self.get)
            #expect(try await served.read(until: "\r\n\r\n" + content).hasSuffix("\r\n\r\n" + content))
            try await served.send(String(Self.next.prefix(2)))
            feed.finish()
            try await served.send(String(Self.next.dropFirst(2)))
            #expect(try await served.read(until: "next.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a computed trailer that holds a line break cuts the answer`() async throws {
            let events = HTTP.Server.Event.Log()
            var served = Served(
                by: Self.streaming(events) {
                    Streamed(status: .ok, content: HTTP.Server.Answer.Chunks(Self.chunks(["one"]), trailers: { [Self.broken] }))
                }
            )
            try await served.send(Self.get)
            #expect(try await served.read(until: "one\r\n").hasSuffix("\r\n\r\n3\r\none\r\n"))
            await #expect(throws: Stream.Memory.Failure.cut) { try await served.ended() }
            #expect(events.all.contains { if case .cut("GET", "/", _, _) = $0 { true } else { false } })
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a streamed answer whose own trailer holds a line break becomes a 500 without a chunk`() async throws {
            let events = HTTP.Server.Event.Log()
            var served = Served(by: Self.streaming(events) { Streamed(status: .ok, content: Self.chunks(["one"]), trailers: [Self.broken]) })
            try await served.send(Self.get)
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 500"))
            #expect(events.all.contains(.unwritable(method: "GET", path: "/")))
            try await served.send(Self.next)
            #expect(try await served.read(until: "next.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a streamed answer that may have no content leaves the connection open`() async throws {
            var served = Served(by: Self.streaming { Streamed(status: .init(204), content: Self.chunks(["one"])) })
            try await served.send(Self.get)
            let head = try await served.read(until: "\r\n\r\n")
            #expect(head.hasPrefix("HTTP/1.1 204"))
            #expect(!head.lowercased().contains("connection: close"))
            try await served.send(Self.next)
            #expect(try await served.read(until: "next.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test(arguments: [get, "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"], [false, true])
        func `a client that ends or cuts its side while an answer waits for a chunk ends the stream`(request: String, isCut: Bool) async throws {
            let (ended, closes) = (Async.Gate(), Closes())
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            feed.onTermination = { _ in ended.open() }
            var served = Served(by: Self.streaming { Streamed(status: .ok, content: .init(chunks)) }, counting: closes)
            try await served.send(request)
            _ = try await served.read(until: "\r\n\r\n")
            if isCut { await served.client.writer.close() } else { try await served.client.writer.finish() }
            await ended.wait()
            await served.task.value
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a request sent before an answer is whole ends the connection after it`() async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            var served = Served(by: Self.streaming { Streamed(status: .ok, content: .init(chunks)) }, capacity: 1)
            try await served.send(Self.get)
            _ = try await served.read(until: "\r\n\r\n")
            try await served.send(Self.next)
            feed.yield([Byte](utf8: "one"))
            feed.finish()
            #expect(try await served.read(until: "\u{0}") == "3\r\none\r\n0\r\n\r\n")
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a client that leaves after the body it sent has ended ends the stream`() async throws {
            let ended = Async.Gate()
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            feed.onTermination = { _ in ended.open() }
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    Task {
                        while await Self.piece(of: request.content) != nil {}
                    }
                    return .streamed(Streamed(status: .ok, content: .init(chunks)))
                }
            )
            var served = Served(by: responder)
            try await served.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\n")
            _ = try await served.read(until: "\r\n\r\n")
            try await served.send("hello")
            try await served.client.writer.finish()
            await ended.wait()
            await served.task.value
        }

        @Test(arguments: ["HEAD", "POST"])
        func `a streamed answer before a large rest reaches a client that still sends`(method: String) async throws {
            let closes = Closes()
            var responder = Self.streaming { Streamed(status: .ok, content: Self.chunks(["one"])) }
            responder.clock = Moved()
            var served = Served(by: responder, counting: closes)
            try await served.send("\(method) / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1000000\r\n\r\n")
            #expect(try await served.read(until: "\u{0}").lowercased().contains("connection: close\r\n"))
            try await served.send(String(repeating: "a", count: 200_000))
            await served.client.close()
            await served.task.value
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `the last streamed answer to HEAD closes the connection without waiting for the client`() async throws {
            let closes = Closes()
            var responder = Self.streaming { Streamed(status: .ok, content: Self.chunks(["one"])) }
            responder.clock = Moved()
            var served = Served(by: responder, counting: closes)
            try await served.send("HEAD / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            await served.task.value
            #expect(try await served.read(until: "\u{0}").hasPrefix("HTTP/1.1 200"))
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a connection idle after a streamed answer is closed after seventy-five seconds`() async throws {
            let clock = Moved()
            var responder = Self.streaming { Streamed(status: .ok, content: Self.chunks(["one"])) }
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send(Self.get)
            #expect(try await served.read(until: "0\r\n\r\n").hasPrefix("HTTP/1.1 200"))
            await clock.awaits(75)
            await clock.advance(75)
            await served.task.value
            #expect(try await served.ended())
        }

        @Test
        func `a switch writes its own fields of the connection in place of those it is given`() async throws {
            let headers: IETF.RFC.`9110`.Message.Headers = [
                Self.field("Connection", "close"),
                Self.field("Upgrade", "other"),
                Self.field("Content-Length", "5"),
                Self.field("Transfer-Encoding", "chunked"),
                Self.field("X-Note", "kept"),
            ]
            let responder = HTTP.Server.Responder(
                log: { _ in },
                switching: { request in
                    do throws(Switch.Refusal) {
                        return .switching(try Switch(upgrading: request, to: "echo", headers: headers, conversation: Parrot()))
                    } catch {
                        return refused(error)
                    }
                }
            )
            var served = Served(by: responder)
            try await served.send(HTTP_Server_Socket_Tests::upgrade)
            #expect(
                try await served.read(until: "\r\n\r\n") == "HTTP/1.1 101 \r\nX-Note: kept\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\n"
            )
            await served.client.close()
            await served.task.value
        }

        @Test(arguments: [
            (
                "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", "Transfer-Encoding", "gzip",
                "Transfer-Encoding: chunked\r\nConnection: close\r\n\r\n3\r\none\r\n0\r\n\r\n"
            ),
            (
                "GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n", "Content-Length", "3",
                "Content-Length: 3\r\nConnection: keep-alive\r\n\r\none"
            ),
        ])
        func `a streamed answer writes its own fields of the connection in place of those it is given`(
            request: String,
            name: String,
            value: String,
            written: String
        ) async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            feed.yield([Byte](utf8: "one"))
            feed.finish()
            var served = Served(
                by: Self.streaming {
                    Streamed(
                        status: .ok,
                        headers: [Self.field(name, value), Self.field("Connection", "x-note")],
                        content: HTTP.Server.Answer.Chunks(chunks, adding: [])
                    )
                }
            )
            try await served.send(request)
            #expect(try await served.read(until: String(written.suffix(5))) == "HTTP/1.1 200 \r\n" + written)
            await served.client.close()
            await served.task.value
        }

        static func piece(of body: HTTP.Server.Body?) async -> [Byte]? {
            var iterator = body?.makeAsyncIterator()
            do throws(HTTP.Server.Body.Error) { return try await iterator?.next() } catch { return nil }
        }
    }
#endif
