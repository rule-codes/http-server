#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Testing

    @Suite struct `HTTP.Server.Responder.Limits Tests` {
        static let request = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static let still = Duration.milliseconds(200)

        static func echoing(limit: Int = 64, connections: Cardinal = Cardinal(UInt(4_096)), on clock: Moved, _ events: Events) -> HTTP.Server.Responder {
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
        func `the limits left out are sixty, seventy-five, sixty and sixty seconds, 4096 connections and a mebibyte of body`() {
            let limits = HTTP.Server.Responder.Limits()
            #expect(limits.head == .seconds(60))
            #expect(limits.silence == .seconds(75))
            #expect(limits.pause == .seconds(60))
            #expect(limits.connections == Cardinal(UInt(4_096)))
            #expect(limits.write == .seconds(60))
            #expect(HTTP.Server.Responder.body == 1_048_576)
        }

        @Test
        func `an answer a visitor does not take is cut after its time, and one that is taken arrives whole`() async throws {
            let length = 32 * 1024 * 1024
            let answer = plain(Swift.String(repeating: "a", count: length))
            let events = Events()
            var responder = HTTP.Server.Responder(log: events.log, answer: { _ in answer })
            responder.limits.write = .seconds(2)
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let slow = try #require(Client(port: port))
            defer { slow.close() }
            slow.send(Self.request)
            #expect(await events.holds { if case .cut = $0 { true } else { false } })
            #expect(await slow.drain() < length)
            let other = try #require(Client(port: port))
            defer { other.close() }
            other.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
            #expect(await other.drain() > length)
        }

        @Test
        func `a head sent a byte at a time gets 408 after its time, while others are served`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let slow = try #require(Client(port: port))
            defer { slow.close() }
            await clock.awaits(60)
            for byte in ["G", "E", "T"] {
                slow.send(byte)
                await clock.advance(19)
            }
            let other = try #require(Client(port: port))
            defer { other.close() }
            other.send(Self.request)
            #expect(await other.read(until: "here").hasPrefix("HTTP/1.1 200"))
            #expect(!(await slow.ended(within: Self.still)))
            await clock.advance(3)
            let answer = await slow.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 408"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(await slow.ended(within: .seconds(5)))
        }

        @Test
        func `a connection that says nothing is closed without an answer after the time of a head`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let silent = try #require(Client(port: port))
            defer { silent.close() }
            await clock.awaits(60)
            await clock.advance(59)
            #expect(!(await silent.ended(within: Self.still)))
            await clock.advance(1)
            #expect(await silent.read(until: "never sent").isEmpty)
        }

        @Test
        func `a connection silent between requests is closed after seventy-five seconds`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            _ = await client.read(until: "here")
            await clock.awaits(75)
            await clock.advance(74)
            #expect(!(await client.ended(within: Self.still)))
            await clock.advance(1)
            #expect(await client.read(until: "never sent").isEmpty)
        }

        @Test
        func `a later request has the time of a head from its first byte`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            _ = await client.read(until: "here")
            await clock.awaits(75)
            await clock.advance(70)
            client.send("GET /")
            await clock.awaits(130)
            await clock.advance(59)
            #expect(!(await client.ended(within: Self.still)))
            await clock.advance(1)
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 408"))
        }

        @Test(arguments: [
            "POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 10\r\n\r\nhalf",
            "POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n4\r\nhalf\r\n",
        ])
        func `a body that stops half way gets 408 sixty seconds after its last piece`(start: String) async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
            defer { client.close() }
            await clock.awaits(60)
            await clock.advance(10)
            client.send(start)
            await clock.awaits(70, times: 2)
            await clock.advance(59)
            #expect(!(await client.ended(within: Self.still)))
            await clock.advance(1)
            let answer = await client.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 408"))
            #expect(answer.lowercased().contains("connection: close"))
        }

        @Test
        func `a body without end gets 413 once it is over the limit, without waiting for its end`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(limit: 8, on: clock, events), events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
            defer { client.close() }
            client.send("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n")
            let chunk = "8000\r\n" + String(repeating: "x", count: 0x8000) + "\r\n"
            for _ in 0..<4 { client.send(chunk) }
            #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
        }

        @Test
        func `a caller who names no limit of a body refuses one over a mebibyte`() async throws {
            let events = Events()
            let responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("took it") })
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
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
            let forms: [@Sendable (Events) -> HTTP.Server.Responder] = [
                { HTTP.Server.Responder(log: $0.log, arriving: read) },
                { HTTP.Server.Responder(log: $0.log, switching: { _ in .answer(.whole(plain("took it"))) }) },
                { HTTP.Server.Responder(log: $0.log, arrivingSwitching: { request in .answer(await read(request)) }) },
            ]
            for form in forms {
                let events = Events()
                let responder = form(events)
                let (server, port) = try await started(responder, events)
                defer { server.cancel() }
                let client = try #require(Client(port: port))
                defer { client.close() }
                client.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1048577\r\n\r\n")
                #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
            }
        }

        @Test
        func `at the limit of connections a further one waits, and is served when an idle one ends`() async throws {
            let clock = Moved()
            let events = Events()
            let (server, port) = try await started(Self.echoing(connections: Cardinal(UInt(3)), on: clock, events), events)
            defer { server.cancel() }
            var idle: [Client] = []
            for _ in 0..<3 { idle.append(try #require(Client(port: port))) }
            defer { for client in idle { client.close() } }
            let further = try #require(Client(port: port))
            defer { further.close() }
            further.send(Self.request)
            #expect(!(await further.ended(within: Self.still)))
            #expect(!events.all.contains { if case .answered = $0 { true } else { false } })
            await clock.awaits(60)
            await clock.advance(60)
            #expect(await further.read(until: "here").hasPrefix("HTTP/1.1 200"))
        }

        @Test
        func `a streamed answer that stays silent is not cut by the limits`() async throws {
            let clock = Moved()
            let events = Events()
            let (chunks, continuation) = AsyncStream<[Byte]>.makeStream()
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            responder.clock = clock
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(Client(port: port))
            defer { client.close() }
            client.send(Self.request)
            continuation.yield([Byte](utf8: "data: one"))
            _ = await client.read(until: "data: one")
            await clock.advance(10_000)
            continuation.yield([Byte](utf8: "data: two"))
            #expect(await client.read(until: "data: two").contains("data: two"))
            continuation.finish()
        }
    }
#endif
