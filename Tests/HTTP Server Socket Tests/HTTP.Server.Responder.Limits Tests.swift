#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Async_Shutdown
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Testing

    @Suite struct `HTTP.Server.Responder.Limits Tests` {
        static let request = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static func echoing(limit: Int = 64, connections: Cardinal = 4_096, on clock: Moved, _ events: HTTP.Server.Event.Log) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(
                limit: { _ in limit },
                deadline: .seconds(3_600),
                log: events.log,
                answer: { _ in plain("here") }
            )
            responder.limits.connections = connections
            responder.clock = clock
            return responder
        }

        @Test
        func `the limits left out are sixty, seventy-five, sixty and sixty seconds, 4096 connections, 500 bytes a second after twenty seconds and a mebibyte of body`() {
            let limits = HTTP.Server.Responder.Limits()
            #expect(limits.head == .seconds(60))
            #expect(limits.silence == .seconds(75))
            #expect(limits.pause == .seconds(60))
            #expect(limits.connections == Cardinal(4_096))
            #expect(limits.write == .seconds(60))
            #expect(limits.rate == HTTP.Server.Responder.Limits.Rate(grace: .seconds(20), bytes: Cardinal(500)))
            #expect(HTTP.Server.Responder.body == 1_048_576)
        }

        @Test
        func `an answer a visitor does not take is cut after its time, and one that is taken arrives whole`() async throws {
            let length = 32 * 1024 * 1024
            let answer = plain(Swift.String(repeating: "a", count: length))
            let events = HTTP.Server.Event.Log()
            var responder = HTTP.Server.Responder(log: events.log, answer: { _ in answer })
            responder.limits.write = .seconds(2)
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let slow = try #require(HTTP.Server.Client(port: port))
            defer { slow.close() }
            slow.send(Self.request)
            #expect(await events.holds { if case .cut = $0 { true } else { false } })
            #expect(await slow.drain() < length)
            let other = try #require(HTTP.Server.Client(port: port))
            defer { other.close() }
            other.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            #expect(await other.drain() > length)
        }

        @Test
        func `a head sent a byte at a time gets 408 after its time, while others are served`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let slow = try #require(HTTP.Server.Client(port: port))
            defer { slow.close() }
            await clock.awaits(60)
            for byte in ["G", "E", "T"] {
                slow.send(byte)
                await clock.advance(19)
            }
            let other = try #require(HTTP.Server.Client(port: port))
            defer { other.close() }
            other.send(Self.request)
            #expect(await other.read(until: "here").hasPrefix("HTTP/1.1 200"))
            #expect(slow.isQuiet)
            await clock.advance(3)
            let answer = await slow.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 408"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(await slow.ended())
        }

        @Test
        func `a connection that says nothing is closed without an answer after the time of a head`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let silent = try #require(HTTP.Server.Client(port: port))
            defer { silent.close() }
            await clock.awaits(60)
            await clock.advance(59)
            #expect(silent.isQuiet)
            await clock.advance(1)
            #expect(await silent.read(until: "never sent").isEmpty)
        }

        @Test
        func `a connection silent between requests is closed after seventy-five seconds`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            _ = await client.read(until: "here")
            await clock.awaits(75)
            await clock.advance(74)
            #expect(client.isQuiet)
            await clock.advance(1)
            #expect(await client.read(until: "never sent").isEmpty)
        }

        @Test
        func `a later request has the time of a head from its first byte`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            _ = await client.read(until: "here")
            await clock.awaits(75)
            await clock.advance(70)
            client.send("GET /")
            await clock.awaits(130)
            await clock.advance(59)
            #expect(client.isQuiet)
            await clock.advance(1)
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 408"))
        }

        @Test(arguments: [
            "POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 10\r\n\r\nhalf",
            "POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nhalf\r\n",
        ])
        func `a body that stops half way gets 408 sixty seconds after its last piece`(start: String) async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            var responder = Self.echoing(on: clock, events)
            responder.limits.rate = HTTP.Server.Responder.Limits.Rate(grace: .seconds(3_600))
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            await clock.awaits(60)
            await clock.advance(10)
            client.send(start)
            await clock.awaits(70, times: 2)
            await clock.advance(59)
            #expect(client.isQuiet)
            await clock.advance(1)
            let answer = await client.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 408"))
            #expect(answer.lowercased().contains("connection: close"))
        }

        @Test(arguments: [
            ("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 100\r\n\r\n", "abcd"),
            ("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n", "4\r\nabcd\r\n"),
        ])
        func `a body of a few bytes every ten seconds gets 408 after twenty seconds`(head: String, piece: String) async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(limit: 1_000, on: clock, events), events)
            defer { server.cancel() }
            let slow = try #require(HTTP.Server.Client(port: port))
            defer { slow.close() }
            slow.send(head)
            await clock.awaits(20)
            await clock.advance(10)
            slow.send(piece)
            await clock.awaits(20)
            await clock.advance(9)
            #expect(slow.isQuiet)
            await clock.advance(1)
            let answer = await slow.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 408"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(await events.holds { if case .answered(_, _, 408, _) = $0 { true } else { false } })
        }

        @Test
        func `a body that stays above the lowest speed is taken whole`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(limit: 100_000, on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            let piece = String(repeating: "x", count: 6_000)
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 24000\r\n\r\n")
            await clock.awaits(20)
            await clock.advance(10)
            client.send(piece)
            await clock.awaits(20)
            await clock.advance(9)
            client.send(piece)
            await clock.awaits(24)
            await clock.advance(4)
            client.send(piece)
            await clock.awaits(36)
            await clock.advance(12)
            client.send(piece)
            #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
        }

        @Test
        func `the time a handler takes between two pieces does not count against a visitor`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (taken, take) = AsyncStream<Void>.makeStream()
            let (released, release) = AsyncStream<Void>.makeStream()
            var responder = HTTP.Server.Responder(
                deadline: .seconds(3_600),
                log: events.log,
                arriving: { request in
                    do throws(HTTP.Server.Body.Error) {
                        if let body = request.content {
                            for try await _ in body {
                                take.yield()
                                for await _ in released { break }
                            }
                        }
                    } catch {
                        return .whole(plain("refused"))
                    }
                    return .whole(plain("took it"))
                }
            )
            responder.clock = clock
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 8\r\n\r\nhalf")
            for await _ in taken { break }
            await clock.advance(100)
            release.finish()
            await clock.awaits(120)
            await clock.advance(19)
            client.send("rest")
            #expect(await client.read(until: "took it").hasPrefix("HTTP/1.1 200"))
        }

        @Test(arguments: [nil, HTTP.Server.Responder.Limits.Rate(bytes: .zero)])
        func `a server without a lowest speed, or with one of zero bytes a second, takes a slow body whole`(rate: HTTP.Server.Responder.Limits.Rate?) async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            var responder = Self.echoing(on: clock, events)
            responder.limits.rate = rate
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            await clock.awaits(60)
            await clock.advance(10)
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 10\r\n\r\nabcd")
            await clock.awaits(70, times: 2)
            await clock.advance(50)
            client.send("efgh")
            await clock.awaits(120)
            await clock.advance(50)
            #expect(client.isQuiet)
            client.send("ij")
            #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
        }

        @Test
        func `the rest of a body nothing reads is cut at the lowest speed too`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            var responder = HTTP.Server.Responder(log: events.log, arriving: { _ in .whole(plain("here")) })
            responder.clock = clock
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let slow = try #require(HTTP.Server.Client(port: port))
            defer { slow.close() }
            slow.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 100\r\n\r\n")
            #expect(await slow.read(until: "here").hasPrefix("HTTP/1.1 200"))
            await clock.awaits(20)
            await clock.advance(10)
            slow.send("abcd")
            await clock.awaits(20)
            await clock.advance(9)
            #expect(slow.isQuiet)
            await clock.advance(1)
            #expect(await slow.ended())
        }

        @Test
        func `a body without end gets 413 once it is over the limit, without waiting for its end`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(limit: 8, on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n")
            let chunk = "8000\r\n" + String(repeating: "x", count: 0x8000) + "\r\n"
            for _ in 0..<4 { client.send(chunk) }
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
        }

        @Test
        func `a caller who names no limit of a body refuses one over a mebibyte`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("took it") })
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1048577\r\n\r\n")
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
        }

        @Test
        func `every other form of responder that names no limit of a body refuses one over a mebibyte`() async throws {
            let read: @Sendable (IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>) async -> HTTP.Server.Answer = { request in
                do throws(HTTP.Server.Body.Error) {
                    if let body = request.content { for try await _ in body {} }
                } catch {
                    return .whole(plain("refused"))
                }
                return .whole(plain("took it"))
            }
            let forms: [@Sendable (HTTP.Server.Event.Log) -> HTTP.Server.Responder] = [
                { HTTP.Server.Responder(log: $0.log, arriving: read) },
                { HTTP.Server.Responder(log: $0.log, switching: { _ in .answer(.whole(plain("took it"))) }) },
                { HTTP.Server.Responder(log: $0.log, arrivingSwitching: { request in .answer(await read(request)) }) },
            ]
            for form in forms {
                let events = HTTP.Server.Event.Log()
                let responder = form(events)
                let (server, port) = try await started(responder, events)
                defer { server.cancel() }
                let client = try #require(HTTP.Server.Client(port: port))
                defer { client.close() }
                client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1048577\r\n\r\n")
                #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
            }
        }

        @Test
        func `at the limit of connections a further one waits, and is served when an idle one ends`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(connections: Cardinal(3), on: clock, events), events)
            defer { server.cancel() }
            var idle: [HTTP.Server.Client] = []
            for _ in 0..<3 { idle.append(try #require(HTTP.Server.Client(port: port))) }
            defer { for client in idle { client.close() } }
            let further = try #require(HTTP.Server.Client(port: port))
            defer { further.close() }
            further.send(Self.request)
            await clock.awaits(60, times: 3)
            idle[0].send(Self.request)
            #expect(await idle[0].read(until: "here").hasPrefix("HTTP/1.1 200"))
            #expect(further.isQuiet)
            #expect(events.all.count { if case .answered = $0 { true } else { false } } <= 1)
            await clock.advance(60)
            #expect(await further.read(until: "here").hasPrefix("HTTP/1.1 200"))
        }

        @Test
        func `a streamed answer that stays silent is not cut by the limits`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            responder.clock = clock
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            continuation.yield([Byte](utf8: "data: one"))
            _ = await client.read(until: "data: one")
            await clock.advance(10_000)
            continuation.yield([Byte](utf8: "data: two"))
            #expect(await client.read(until: "data: two").contains("data: two"))
            continuation.finish()
        }

        static let endless = Duration(attoseconds: .max)

        static func unlimited(_ answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> HTTP.Server.Answer) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(limit: { _ in .max }, deadline: endless, log: { _ in }, answer: answer)
            responder.limits = HTTP.Server.Responder.Limits(
                head: endless,
                silence: endless,
                pause: endless,
                write: endless,
                rate: HTTP.Server.Responder.Limits.Rate(grace: endless, bytes: Cardinal.max)
            )
            return responder
        }

        @Test
        func `the longest time a duration can state is a limit like any other over HTTP1`() async throws {
            var served = Served(by: Self.unlimited { .whole(plain("got \(($0.content ?? []).count)")) })
            for _ in 0..<2 {
                try await served.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello")
                #expect(try await served.read(until: "got 5").hasPrefix("HTTP/1.1 200"))
            }
            try await served.send("nonsense\r\n\r\n")
            #expect(try await served.read(until: "\u{0}").hasPrefix("HTTP/1.1 400"))
            await served.task.value
        }

        @Test
        func `the longest time a duration can state is a limit like any other over HTTP2`() async throws {
            var client = try Multiplexed(by: Self.unlimited { .whole(plain("got \(($0.content ?? []).count)")) })
            for _ in 0..<2 {
                let id = try await client.ask("POST", "/", end: .open)
                try await client.send("hello", on: id, end: .ended)
                #expect(try await client.answer(on: id).text == "got 5")
            }
            client.served.shutdown.request()
            try await client.read { _ in false }
            let goaway = client.goaway
            #expect(goaway?.code == HTTP2.Error.Code.none)
            await client.close()
        }

        @Test
        func `a server asked to stop within the longest time stops once its answers are done`() async throws {
            let responder = Self.unlimited { _ in .whole(plain("here")) }
            let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(responder)
            let running = Task { await listener.run(within: Self.endless) }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
            running.cancel()
            await running.value
        }

        @Test
        func `a server asked to stop within a time below zero stops at once`() async throws {
            let (arrived, cancelled) = (Async.Gate(), Async.Gate())
            let responder = Self.unlimited { _ in
                arrived.open()
                for await _ in AsyncStream<Never>.makeStream().stream {}
                cancelled.open()
                return .whole(plain("never"))
            }
            let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(responder)
            let running = Task { await listener.run(within: Duration(attoseconds: .min)) }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await arrived.wait()
            running.cancel()
            await cancelled.wait()
            await running.value
        }

        @Test
        func `a server with room for every connection answers a second while the first is idle`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(Self.echoing(connections: Cardinal.max, on: Moved(), events), events)
            defer { server.cancel() }
            let idle = try #require(HTTP.Server.Client(port: port))
            defer { idle.close() }
            idle.send(Self.request)
            #expect(await idle.read(until: "here").hasPrefix("HTTP/1.1 200"))
            let other = try #require(HTTP.Server.Client(port: port))
            defer { other.close() }
            other.send(Self.request)
            #expect(await other.read(until: "here").hasPrefix("HTTP/1.1 200"))
        }
    }
#endif
