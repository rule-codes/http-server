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
    import Ownership
    import Socket
    import Socket_Event
    import Stream
    import Stream_Test_Support
    import Testing

    @Suite struct `HTTP.Server.Responder Tests` {
        static let get = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static let last = "GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n"

        static let told: [HTTP.Server.Responder] = [
            HTTP.Server.Responder(log: { _ in }, answer: { _, facts in .whole(plain(Certificate.line(facts))) }),
            HTTP.Server.Responder(log: { _ in }, arriving: { _, facts in .whole(plain(Certificate.line(facts))) }),
            HTTP.Server.Responder(log: { _ in }, switching: { _, facts in .answer(.whole(plain(Certificate.line(facts)))) }),
            HTTP.Server.Responder(log: { _ in }, arrivingSwitching: { _, facts in .answer(.whole(plain(Certificate.line(facts)))) }),
        ]

        static func parroting(_ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log()) -> HTTP.Server.Responder {
            HTTP.Server.Responder(
                log: events.log,
                switching: { request in
                    do throws(Switch.Refusal) {
                        if request.method == .connect { return .switching(try Switch(tunnelling: request, conversation: Parrot())) }
                        return .switching(try Switch(upgrading: request, to: "echo", conversation: Parrot()))
                    } catch {
                        return refused(error)
                    }
                }
            )
        }

        @Test
        func `a conversation in memory answers each request and ends cleanly after the last`() async throws {
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { request in plain("at \(request.target.reference ?? "").") })
            var served = Served(by: responder)
            try await served.send("GET /one HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let first = try await served.read(until: "at /one.")
            #expect(first.hasPrefix("HTTP/1.1 200"))
            #expect(!first.lowercased().contains("connection: close"))
            try await served.send("GET /two HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            let second = try await served.read(until: "at /two.")
            #expect(second.hasPrefix("HTTP/1.1 200"))
            #expect(try await served.ended())
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a streamed answer in memory ends cleanly after its last chunk`() async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            var served = Served(by: responder)
            try await served.send(Self.last)
            feed.yield([Byte](utf8: "one"))
            #expect(try await served.read(until: "one").hasPrefix("HTTP/1.1 200"))
            feed.finish()
            #expect(try await served.read(until: "0\r\n\r\n").hasSuffix("0\r\n\r\n"))
            #expect(try await served.ended())
            await served.client.close()
            await served.task.value
        }

        @Test(arguments: told.indices, [("HTTP/1.1", "1.1"), ("HTTP/1.0", "1.0")])
        func `each form of the function reads the version of the request and the value of the layer beneath`(
            form: Int,
            version: (line: String, told: String)
        ) async throws {
            var served = Served(by: Self.told[form], below: Certificate(name: "ada"))
            try await served.send("GET / \(version.line)\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            #expect(try await served.read(until: "over \(version.told).").hasSuffix("\r\n\r\nada over \(version.told)."))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `facts give the addresses they were made with, and no value of another type`() throws {
            let facts = HTTP.Server.Responder.Facts(
                peer: .ipv4(.loopback(port: 1)),
                local: .ipv4(.loopback(port: 2)),
                version: try IETF.RFC.`9110`.Version(major: 2, minor: 0),
                below: Certificate(name: "ada")
            )
            #expect(Self.port(facts.peer) == 1)
            #expect(Self.port(facts.local) == 2)
            #expect(facts.version.major == 2)
            #expect(facts.below(as: Certificate.self) == Certificate(name: "ada"))
            #expect(facts.below(as: String.self) == nil)
        }

        @Test
        func `a caller of the pair says who is connected`() async throws {
            let told = Async.Promise<HTTP.Server.Responder.Facts>()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _, facts in
                    told.fulfill(facts)
                    return .whole(plain("told"))
                }
            )
            var served = Served(by: responder, peer: .ipv4(.loopback(port: 1)), local: .ipv4(.loopback(port: 2)))
            try await served.send(Self.last)
            let facts = await told.value()
            #expect(Self.port(facts.peer) == 1)
            #expect(Self.port(facts.local) == 2)
            #expect(facts.below(as: Certificate.self) == nil)
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a socket a caller accepted itself is served with its addresses and the value of the caller`() async throws {
            let listener = try await Socket.Listener(on: .ipv4(.loopback(port: 0)), io: .platform())
            let port = try #require(Self.port(try listener.address))
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send(Self.last)
            let told = Async.Promise<HTTP.Server.Responder.Facts>()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _, facts in
                    told.fulfill(facts)
                    return .whole(plain(Certificate.line(facts)))
                }
            )
            async let answer = client.read(until: "over 1.1.")
            let accepted = try await listener.accept()
            await responder.converse(over: accepted.connection, below: Certificate(name: "ada"))
            let facts = await told.value()
            #expect(Self.port(facts.local) == port)
            #expect(Self.port(facts.peer) == client.port)
            #expect(await answer.hasSuffix("ada over 1.1."))
            await listener.close()
        }

        @Test(arguments: [upgrade, "CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n"])
        func `a switched conversation goes on over any pair, first with the bytes that came early`(request: String) async throws {
            var served = Served(by: Self.parroting())
            try await served.send(request + "early")
            let answer = try await served.read(until: "early")
            #expect(answer.hasPrefix(request == upgrade ? "HTTP/1.1 101" : "HTTP/1.1 200"))
            #expect(answer.hasSuffix("\r\n\r\nearly"))
            try await served.send("later")
            #expect(try await served.read(until: "later") == "later")
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a switched conversation over any pair goes on over a socket`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.parroting(events), events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send(upgrade + "early")
            #expect(await client.read(until: "early").hasSuffix("\r\n\r\nearly"))
        }

        @Test
        func `a switch made for sockets alone gets 500 over another pair`() async throws {
            let events = HTTP.Server.Event.Log()
            var served = Served(by: HTTP.Server.Responder(log: events.log, switching: switching))
            try await served.send(upgrade)
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 500"))
            #expect(events.all.contains(.unwritable(method: "GET", path: "/echo")))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `an idle conversation asked to stop ends`() async throws {
            var served = Served(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            try await served.send(Self.get)
            _ = try await served.read(until: "here")
            served.shutdown.request()
            await served.task.value
            #expect(try await served.ended())
        }

        @Test
        func `a conversation asked to stop finishes its answer, however long it takes, and then closes`() async throws {
            let clock = Moved()
            let arrived = Async.Gate()
            let release = Async.Gate()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    arrived.open()
                    await release.wait()
                    return plain("whole answer")
                }
            )
            responder.deadline = nil
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send(Self.get)
            await arrived.wait()
            served.shutdown.request()
            await clock.advance(100_000)
            release.open()
            let answer = try await served.read(until: "whole answer")
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(try await served.ended())
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a cancelled conversation cuts its answer`() async throws {
            let arrived = Async.Gate()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return plain("never")
                }
            )
            responder.deadline = nil
            var served = Served(by: responder)
            try await served.send(Self.get)
            await arrived.wait()
            served.task.cancel()
            await served.task.value
            await #expect(throws: Stream.Memory.Failure.cut) { try await served.ended() }
        }

        @Test(arguments: ["HTTP/1.1", "HTTP/1.0"])
        func `a streamed answer that is cancelled is cut, not ended cleanly`(version: String) async throws {
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            var served = Served(by: responder)
            try await served.send("GET / \(version)\r\nHost: localhost\r\n\r\n")
            feed.yield([Byte](utf8: "one."))
            var received = try await served.read(until: "one.")
            served.task.cancel()
            await served.task.value
            await #expect(throws: Stream.Memory.Failure.cut) { received += try await served.read(until: "never sent") }
            #expect(!received.contains("0\r\n\r\n"))
        }

        @Test
        func `a reader that leaves while a chunk is being written ends the stream`() async throws {
            let ended = Async.Gate()
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            feed.onTermination = { _ in ended.open() }
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            var served = Served(by: responder, capacity: 1_024)
            try await served.send(Self.get)
            _ = try await served.read(until: "\r\n\r\n")
            feed.yield([Byte](repeating: Byte(bitPattern: 0), count: 4_096))
            _ = try await served.read(until: "1000\r\n")
            try await served.client.writer.finish()
            await ended.wait()
            served.task.cancel()
            await served.task.value
        }

        static func port(_ address: Socket.Address?) -> Int? {
            guard case .ipv4(let address) = address else { return nil }
            return Int(address.port.rawValue)
        }

        @Test(arguments: [true, false])
        func `what a client sends after a refusal is taken until it ends or breaks off`(isWhole: Bool) async throws {
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("never") })
            responder.clock = Moved()
            var served = Served(by: responder)
            try await served.send("GET / HTTP/1.1\r\n Host: localhost\r\n\r\n")
            #expect(try await served.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 400"))
            #expect(try await served.ended())
            try await served.send(String(repeating: "a", count: 200_000))
            if isWhole { try await served.client.writer.finish() } else { await served.client.writer.close() }
            await served.task.value
        }

        @Test
        func `a refusal its client does not take is cut, not ended cleanly`() async throws {
            let clock = Moved()
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("never") })
            responder.clock = clock
            var served = Served(by: responder, capacity: 8)
            try await served.send("\u{0}\r\n\r\n")
            await clock.awaits(60, times: 3)
            await clock.advance(60)
            await clock.awaits(61)
            await #expect(throws: Stream.Memory.Failure.cut) {
                while !(try await served.ended()) {}
            }
            await served.client.close()
            await served.task.value
        }

        @Test(arguments: [true, false])
        func `a switched conversation over any pair is logged as cut only when it fails`(isWhole: Bool) async throws {
            let events = HTTP.Server.Event.Log()
            var served = Served(by: Self.parroting(events))
            try await served.send(upgrade)
            _ = try await served.read(until: "\r\n\r\n")
            if isWhole { try await served.client.writer.finish() } else { await served.client.writer.close() }
            await served.task.value
            #expect(events.all.contains { if case .cut("GET", "/echo", _, _) = $0 { true } else { false } } == !isWhole)
        }

        @Test
        func `a conversation whose end cannot be sent ends all the same`() async throws {
            let ends = Stream.Memory.pair()
            var client = ends.first
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })
            let server = Ownership.Latch(Stream.Duplex(reader: ends.second.reader, writer: Unended(below: ends.second.writer)))
            let conversing = Task { if let server = server.take() { await responder.converse(over: server) } }
            let request = [Byte](utf8: Self.last)
            try await client.writer.write(request.span)
            await conversing.value
            let answer = try await Stream.Laws.read(once: &client.reader, maximum: 4_096)
            #expect(String(decoding: answer.bytes, as: UTF8.self).hasSuffix("here"))
        }
    }
#endif
