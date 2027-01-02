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
    import Testing

    @Suite struct `HTTP.Server.Responder.Listener Tests` {
        static let request = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static func bound(_ responder: HTTP.Server.Responder, port: IETF.RFC.`3986`.URI.Port = 0) async throws -> HTTP.Server.Responder.Listener {
            try await responder.bind(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: port)
        }

        static func held(_ arrived: Async.Gate, until release: Async.Gate, on clock: Moved, _ events: HTTP.Server.Event.Log) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in
                    arrived.open()
                    await release.wait()
                    return plain("whole answer")
                }
            )
            responder.deadline = nil
            responder.clock = clock
            return responder
        }

        static func endless(_ arrived: Async.Gate, on clock: Moved, _ events: HTTP.Server.Event.Log) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return plain("never")
                }
            )
            responder.deadline = nil
            responder.clock = clock
            return responder
        }

        @Test
        func `a bound listener knows its port before it runs, and answers who came before`() async throws {
            let events = HTTP.Server.Event.Log()
            let listener = try await Self.bound(HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") }))
            #expect(listener.port != 0)
            #expect(`HTTP.Server.Responder Tests`.port(listener.address) == Int(listener.port.value))
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            #expect(events.all.isEmpty)
            let running = Task { await listener.run() }
            #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
            #expect(events.all.first == .started(host: "127.0.0.1", port: Int(listener.port.value)))
            running.cancel()
            await running.value
            #expect(events.all.last == .stopped)
        }

        @Test
        func `the answer reads the addresses of its connection`() async throws {
            let told = Async.Promise<HTTP.Server.Responder.Facts>()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _, facts in
                    told.fulfill(facts)
                    return .whole(plain("told"))
                }
            )
            let listener = try await Self.bound(responder)
            let running = Task { await listener.run() }
            defer { running.cancel() }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            let facts = await told.value()
            #expect(`HTTP.Server.Responder Tests`.port(facts.local) == Int(listener.port.value))
            #expect(`HTTP.Server.Responder Tests`.port(facts.peer) == client.port)
        }

        @Test
        func `a listener that is closed instead of run leaves who came before, and does not run`() async throws {
            let events = HTTP.Server.Event.Log()
            let listener = try await Self.bound(HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") }))
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await listener.close()
            #expect(await client.isLeft())
            await listener.run()
            #expect(events.all.isEmpty)
        }

        @Test
        func `a listener runs once`() async throws {
            let events = HTTP.Server.Event.Log()
            let listener = try await Self.bound(HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") }))
            let running = Task { await listener.run() }
            running.cancel()
            await running.value
            await listener.run()
            #expect(events.all == [.started(host: "127.0.0.1", port: Int(listener.port.value)), .stopped])
        }

        @Test
        func `one request to stop ends two servers, and a running answer without a time takes as long as it needs`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let held = try await Self.bound(Self.held(arrived, until: release, on: clock, events))
            let other = try await Self.bound(HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("other") }))
            let shutdown = Async.Shutdown()
            let running = Task {
                await shutdown.scope {
                    async let first: Void = held.run(within: nil)
                    async let second: Void = other.run(within: nil)
                    _ = await (first, second)
                }
            }
            let idle = try #require(HTTP.Server.Client(port: Int(other.port.value)))
            defer { idle.close() }
            idle.send(Self.request)
            _ = await idle.read(until: "other")
            let client = try #require(HTTP.Server.Client(port: Int(held.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await arrived.wait()
            shutdown.request()
            #expect(await idle.read(until: "never sent").isEmpty)
            await clock.advance(100_000)
            #expect(events.all.last != .stopped)
            release.open()
            let answer = await client.read(until: "never sent")
            await running.value
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.hasSuffix("whole answer"))
            #expect(answer.lowercased().contains("connection: close"))
            #expect(HTTP.Server.Client(port: Int(held.port.value)) == nil)
            #expect(events.all.last == .stopped)
        }

        @Test
        func `a stop cuts what still runs when its time is over`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let arrived = Async.Gate()
            let listener = try await Self.bound(Self.endless(arrived, on: clock, events))
            let shutdown = Async.Shutdown()
            let running = Task { await shutdown.scope { await listener.run(within: .seconds(10)) } }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await arrived.wait()
            shutdown.request()
            await clock.awaits(10)
            await clock.advance(9)
            #expect(events.all.last != .stopped)
            await clock.advance(1)
            await running.value
            #expect(!(await client.read(until: "never sent").contains(" 200 ")))
            #expect(events.all.contains { if case .cut = $0 { true } else { false } })
            #expect(events.all.last == .stopped)
        }

        @Test
        func `a streamed answer goes on after a request to stop, and ends within its time`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks)) }
            )
            responder.clock = clock
            let listener = try await Self.bound(responder)
            let shutdown = Async.Shutdown()
            let running = Task { await shutdown.scope { await listener.run(within: .seconds(10)) } }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            feed.yield([Byte](utf8: "one"))
            _ = await client.read(until: "one")
            shutdown.request()
            await clock.awaits(10)
            feed.yield([Byte](utf8: "two"))
            #expect(await client.read(until: "two").contains("two"))
            await clock.advance(10)
            await running.value
            #expect(events.all.last == .stopped)
        }

        @Test
        func `an answer without a time limit is never cut`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let responder = Self.held(arrived, until: release, on: clock, events)
            #expect(responder.deadline == nil)
            let listener = try await Self.bound(responder)
            let running = Task { await listener.run() }
            defer { running.cancel() }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await arrived.wait()
            await clock.advance(1_000_000)
            release.open()
            #expect(await client.read(until: "whole answer").hasPrefix("HTTP/1.1 200"))
            #expect(!events.all.contains { if case .cut = $0 { true } else { false } })
        }

        @Test
        func `a server that is full ends when it is stopped, once its answer is whole`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (arrived, release) = (Async.Gate(), Async.Gate())
            var responder = Self.held(arrived, until: release, on: clock, events)
            responder.limits.connections = 1
            let listener = try await Self.bound(responder)
            let running = Task { await listener.run(within: nil) }
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            client.send(Self.request)
            await arrived.wait()
            running.cancel()
            release.open()
            #expect(await client.read(until: "never sent").hasSuffix("whole answer"))
            await running.value
            #expect(events.all.last == .stopped)
        }
    }
#endif
