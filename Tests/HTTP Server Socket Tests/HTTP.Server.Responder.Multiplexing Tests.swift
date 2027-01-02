#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Async_Shutdown
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Stream
    import Stream_Test_Support
    import Testing

    @Suite struct `HTTP.Server.Responder.Multiplexing Tests` {
        static func limited(_ change: (inout HTTP2.Connection.Limits) -> Void) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })
            change(&responder.multiplexing.limits)
            return responder
        }

        static func waiting(_ arrived: Async.Gate, until release: Async.Gate, on clock: Moved? = nil, _ events: HTTP.Server.Event.Log = HTTP.Server.Event.Log()) -> HTTP.Server.Responder {
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in
                    arrived.open()
                    await release.wait()
                    return plain("whole answer")
                }
            )
            responder.deadline = nil
            if let clock { responder.clock = clock }
            return responder
        }

        @Test
        func `connections that wait for their functions hold no thread, so another connection is answered`() async throws {
            let release = Async.Gate()
            let arrivals = (0..<256).map { _ in Async.Gate() }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for arrived in arrivals {
                    group.addTask {
                        var client = try Multiplexed(by: Self.waiting(arrived, until: release))
                        let id = try await client.ask("/")
                        #expect(try await client.answer(on: id).text == "whole answer")
                        await client.close()
                    }
                }
                for arrived in arrivals { await arrived.wait() }
                var client = try Multiplexed(by: Self.limited { _ in })
                let id = try await client.ask("/")
                #expect(try await client.answer(on: id).text == "here")
                await client.close()
                release.open()
                try await group.waitForAll()
            }
        }

        @Test
        func `a stop sends GOAWAY, lets the running stream finish, takes no new one and ends`() async throws {
            let (arrived, release) = (Async.Gate(), Async.Gate())
            var client = try Multiplexed(by: Self.waiting(arrived, until: release))
            let id = try await client.ask("/")
            await arrived.wait()
            client.served.shutdown.request()
            try await client.read { $0.goaway != nil }
            let seen1 = client.goaway
            #expect(seen1?.code == HTTP2.Error.Code.none)
            let seen2 = client.goaway
            #expect(seen2?.last == id)
            #expect(throws: HTTP2.Connection.Error.closing) { try client.engine.open([]) }
            release.open()
            #expect(try await client.answer(on: id).text == "whole answer")
            try await client.read { _ in false }
            let hasEnded = client.hasEnded
            #expect(hasEnded)
            await client.close()
        }

        @Test
        func `a connection that is asked to stop ends when its client resets the last stream`() async throws {
            for _ in 0..<500 {
                let (arrived, release) = (Async.Gate(), Async.Gate())
                var client = try Multiplexed(by: Self.waiting(arrived, until: release))
                let id = try await client.ask("/")
                await arrived.wait()
                client.served.shutdown.request()
                try await client.read { $0.goaway != nil }
                try await client.settled()
                try client.engine.reset(id, .cancel)
                try await client.flush()
                try await client.read { _ in false }
                let hasEnded = client.hasEnded
                #expect(hasEnded)
                release.open()
                await client.close()
            }
        }

        @Test
        func `a fault of the connection ends it and its streams, and the log says so`() async throws {
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let events = HTTP.Server.Event.Log()
            var client = try Multiplexed(by: Self.waiting(arrived, until: release, events))
            _ = try await client.ask("/")
            await arrived.wait()
            let increment = try #require(HTTP2.Frame.Window.Increment(rawValue: 0x7FFF_FFFF))
            try await client.write(.window(.init(stream: .connection, increment: increment)))
            try await client.read { _ in false }
            let goaway = client.goaway
            #expect(goaway?.code == .flowControl)
            release.open()
            await client.close()
            #expect(events.all == [.refused(status: nil)])
        }

        @Test
        func `a connection whose client leaves closes its reader and its writer once`() async throws {
            let closes = Closes()
            var client = try Multiplexed(by: Self.limited { _ in }, counting: closes)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).text == "here")
            await client.close()
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a stop ends an idle connection with GOAWAY`() async throws {
            var client = try Multiplexed(by: Self.limited { _ in })
            let id = try await client.ask("/")
            _ = try await client.answer(on: id)
            client.served.shutdown.request()
            try await client.read { _ in false }
            let seen3 = client.goaway
            #expect(seen3?.code == HTTP2.Error.Code.none)
            await client.close()
        }

        @Test
        func `a stream that still runs when the stated time is over is cancelled`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            let (arrived, cancelled) = (Async.Gate(), Async.Gate())
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { _ in
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    cancelled.open()
                    return plain("never")
                }
            )
            responder.deadline = nil
            responder.clock = clock
            responder.multiplexing.preface = .accepted
            let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(responder)
            let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
            defer { client.close() }
            var engine = try HTTP2.Connection(role: .client)
            _ = try engine.open([(":method", "GET"), (":scheme", "http"), (":authority", "localhost"), (":path", "/")].map { .init(HTTP2.Field(name: $0.0, value: $0.1)) }, end: .ended)
            client.send(engine.takeOutput().map(\.bitPattern))
            let running = Task { await listener.run(within: .seconds(100)) }
            await arrived.wait()
            running.cancel()
            await clock.awaits(100)
            #expect(!cancelled.isOpen)
            await clock.advance(100)
            await cancelled.wait()
            await running.value
            #expect(events.all.last == .stopped)
        }

        @Test
        func `more resets than the limit end the connection`() async throws {
            var client = try Multiplexed(by: Self.limited { $0.resets = 3 })
            for _ in 0..<4 {
                let id = try await client.ask("POST", "/", end: .open)
                try client.engine.reset(id, .cancel)
                try await client.flush()
            }
            try await client.read { $0.goaway != nil }
            let seen4 = client.goaway
            #expect(seen4?.code == .enhanceYourCalm)
            await client.close()
        }

        @Test
        func `more requests that must be refused than the limit end the connection`() async throws {
            var client = try Multiplexed(by: Self.limited { $0.resets = 3 })
            for _ in 0..<4 { _ = try await client.ask("/", [("connection", "close")]) }
            try await client.read { $0.goaway != nil }
            let seen5 = client.goaway
            #expect(seen5?.code == .enhanceYourCalm)
            await client.close()
        }

        @Test
        func `a task that goes on after its reset still counts, so resets do not pile up work`() async throws {
            let release = Async.Gate()
            let (running, started) = AsyncStream<Void>.makeStream()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    started.yield()
                    await release.wait()
                    return plain("here")
                }
            )
            responder.multiplexing.settings.maximumConcurrentStreams = 1
            var client = try Multiplexed(by: responder)
            var starts = running.makeAsyncIterator()
            for _ in 0..<2 {
                let id = try await client.ask("/")
                _ = await starts.next()
                try client.engine.reset(id, .cancel)
                try await client.flush()
            }
            let third = try await client.ask("/")
            #expect(try await client.answer(on: third).reset == .refusedStream)
            release.open()
            await client.close()
        }

        @Test(arguments: [HTTP2.Connection.Flood.settings, .pings])
        func `more settings or pings than the limit end the connection`(flood: HTTP2.Connection.Flood) async throws {
            var client = try Multiplexed(
                by: Self.limited {
                    $0.settings = 3
                    $0.pings = 3
                }
            )
            for _ in 0..<4 {
                if flood == .pings { try client.engine.ping(.init(rawValue: 7)) } else { try client.engine.update([]) }
            }
            try await client.flush()
            try await client.read { $0.goaway != nil }
            let seen6 = client.goaway
            #expect(seen6?.code == .enhanceYourCalm)
            await client.close()
        }

        @Test
        func `more empty frames than the limit end the connection`() async throws {
            var client = try Multiplexed(by: Self.limited { $0.empties = 3 })
            let id = try await client.ask("POST", "/", end: .open)
            for _ in 0..<4 { try await client.write(.data(.init(stream: id, bytes: []))) }
            try await client.read { $0.goaway != nil }
            let seen7 = client.goaway
            #expect(seen7?.code == .enhanceYourCalm)
            await client.close()
        }

        @Test
        func `a header list over the limit resets its stream alone, and a header block over the limit ends the connection`() async throws {
            var client = try Multiplexed(by: Self.limited { $0.fields = 1_000 })
            let id = try await client.ask("/", [("x", String(repeating: "a", count: 2_000))])
            #expect(try await client.answer(on: id).reset == .enhanceYourCalm)
            let next = try await client.ask("/")
            #expect(try await client.answer(on: next).text == "here")
            _ = try await client.ask("/", [("x", String(repeating: "~", count: 20_000))])
            try await client.read { $0.goaway != nil }
            let seen8 = client.goaway
            #expect(seen8?.code == .enhanceYourCalm)
            await client.close()
        }

        @Test
        func `a content longer than stated is a fault, and one over the limit gets 413`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(limit: { _ in 8 }, log: { _ in }, answer: { _ in plain("here") }))
            let long = try await client.ask("POST", "/", [("content-length", "2")], end: .open)
            try await client.send("four", on: long)
            #expect(try await client.answer(on: long).reset == .protocol)
            let large = try await client.ask("POST", "/", end: .open)
            try await client.send("more than eight", on: large)
            #expect(try await client.answer(on: large).status == "413")
            await client.close()
        }

        @Test
        func `a connection without a stream is left after its time`() async throws {
            let clock = Moved()
            var responder = Self.limited { _ in }
            responder.clock = clock
            var client = try Multiplexed(by: responder)
            await clock.awaits(60)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).text == "here")
            await clock.awaits(75)
            await clock.advance(75)
            try await client.read { $0.goaway != nil }
            let seen9 = client.goaway
            #expect(seen9?.code == HTTP2.Error.Code.none)
            await client.close()
        }

        @Test
        func `the time without a stream starts when the last answer is sent, although the client says nothing`() async throws {
            for _ in 0..<20 {
                let clock = Moved()
                let (arrived, release) = (Async.Gate(), Async.Gate())
                var client = try Multiplexed(by: Self.waiting(arrived, until: release, on: clock))
                client.isGreedy = false
                let id = try await client.ask("/")
                await arrived.wait()
                try await client.settled()
                release.open()
                #expect(try await client.answer(on: id).text == "whole answer")
                await clock.awaits(75)
                await clock.advance(75)
                try await client.read { $0.goaway != nil }
                let goaway = client.goaway
                #expect(goaway?.code == HTTP2.Error.Code.none)
                await client.close()
            }
        }

        @Test
        func `an answer whose window opens while its time runs out ends whole, reset, or cut with its connection`() async throws {
            for _ in 0..<2_000 {
                let clock = Moved()
                var responder = HTTP.Server.Responder(
                    log: { _ in },
                    answer: { _ in .streamed(.init(status: .ok, content: `HTTP.Server.Answer.Chunks Tests`.source(["here"]))) }
                )
                responder.clock = clock
                responder.deadline = nil
                responder.limits.write = .seconds(50)
                responder.limits.silence = .seconds(1_000_000)
                var settings = HTTP2.Settings()
                settings.initialWindowSize = 0
                var client = try Multiplexed(by: responder, settings: settings)
                let id = try await client.ask("/")
                try await client.read { $0.streams[id]?.status != nil }
                try await client.settled()
                try client.credit(4, on: id)
                async let advanced: Void = clock.advance(50)
                try await client.flush()
                await advanced
                do {
                    let answer = try await client.answer(on: id)
                    #expect(answer.isWhole ? answer.text == "here" : answer.reset == .cancel)
                } catch Stream.Memory.Failure.cut {}
                await client.close()
            }
        }

        @Test
        func `a body that stops for longer than its time gets 408`() async throws {
            let clock = Moved()
            var responder = Self.limited { _ in }
            responder.clock = clock
            responder.deadline = nil
            responder.limits.rate = nil
            responder.limits.pause = .seconds(50)
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(50)
            await clock.advance(50)
            #expect(try await client.answer(on: id).status == "408")
            await client.close()
        }

        @Test(arguments: [false, true])
        func `an answer whose reader opens no window is reset after its time, and the connection goes on`(isStreamed: Bool) async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            var responder = HTTP.Server.Responder(
                log: events.log,
                answer: { request in
                    let text = request.method == .get ? "here" : ""
                    return isStreamed ? .streamed(.init(status: .ok, content: `HTTP.Server.Answer.Chunks Tests`.source([text]))) : .whole(plain(text))
                }
            )
            responder.clock = clock
            responder.deadline = nil
            responder.limits.write = .seconds(50)
            responder.limits.silence = .seconds(1_000_000)
            var settings = HTTP2.Settings()
            settings.initialWindowSize = 0
            var client = try Multiplexed(by: responder, settings: settings)
            let id = try await client.ask("/slow")
            try await client.read { $0.streams[id]?.status != nil }
            var seconds = 0
            while client.streams[id]?.reset == nil {
                await clock.advance(1)
                try await client.settled()
                seconds += 1
            }
            #expect(seconds >= 50)
            #expect(try await client.answer(on: id).reset == .cancel)
            #expect(await events.holds { $0 == .cut(method: "GET", path: "/slow", status: 200, after: .seconds(50)) })
            let next = try await client.ask("HEAD", "/")
            #expect(try await client.answer(on: next).status == "200")
            await client.close()
        }

        @Test
        func `an answer that a slow reader takes share by share is not cut`() async throws {
            let clock = Moved()
            let share = 16_384
            let large = String(repeating: "a", count: 3 * share)
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain(large) })
            responder.clock = clock
            responder.deadline = nil
            responder.limits.write = .seconds(50)
            var settings = HTTP2.Settings()
            settings.initialWindowSize = UInt32(share)
            var client = try Multiplexed(by: responder, settings: settings)
            client.isGreedy = false
            let id = try await client.ask("/")
            for round in 1...2 {
                try await client.read { ($0.streams[id]?.body.count ?? 0) >= round * share }
                await clock.awaits(round * 50)
                await clock.advance(50)
                await clock.awaits((round + 1) * 50)
                try client.credit(share, on: id)
                try await client.flush()
            }
            #expect(try await client.answer(on: id).text == large)
            await client.close()
        }

        @Test
        func `settings that HTTP2 does not allow end each connection at once, and the log says so`() async throws {
            let events = HTTP.Server.Event.Log()
            var responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") })
            responder.multiplexing.settings.initialWindowSize = .max
            let client = try Multiplexed(by: responder)
            await client.served.task.value
            #expect(events.all == [.refused(status: nil)])
            await client.close()
        }

        @Test
        func `a widening that the window of a connection cannot hold is left out`() async throws {
            var responder = Self.limited { _ in }
            responder.multiplexing.widening = HTTP2.Frame.Window.Increment(rawValue: 0x7FFF_FFFF)
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).text == "here")
            let window = client.engine.sendingWindow(of: .connection)
            #expect(window?.available == 65_535)
            await client.close()
        }

        @Test(arguments: [(29, false), (30, true)])
        func `requests that must be refused are counted anew after each period`(wait: Int, goesOn: Bool) async throws {
            let clock = Moved()
            var responder = Self.limited { $0.resets = 3 }
            responder.clock = clock
            var client = try Multiplexed(by: responder)
            for count in 1...6 {
                if client.goaway != nil { break }
                let id = try await client.ask("/", [("connection", "close")])
                try await client.read { $0.streams[id]?.reset != nil }
                try await client.settled()
                if count == 3 { await clock.advance(wait) }
            }
            let goaway = client.goaway
            #expect((goaway == nil) == goesOn)
            await client.close()
        }

        @Test
        func `each request that must be refused is logged once`() async throws {
            let events = HTTP.Server.Event.Log()
            var client = try Multiplexed(by: HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") }))
            for count in 1...2 {
                let id = try await client.ask("/", [("connection", "close")])
                #expect(try await client.answer(on: id).reset == .protocol)
                try await client.settled()
                #expect(events.all == Array(repeating: .refused(status: nil), count: count))
            }
            await client.close()
        }

        @Test
        func `an answer that takes longer than its deadline becomes 503`() async throws {
            let clock = Moved()
            let events = HTTP.Server.Event.Log()
            var responder = HTTP.Server.Responder(
                deadline: .seconds(10),
                log: events.log,
                answer: { _ in
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return plain("late")
                }
            )
            responder.clock = clock
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/slow?a=b")
            await clock.awaits(10)
            await clock.advance(10)
            #expect(try await client.answer(on: id).status == "503")
            #expect(await events.holds { if case .cut("GET", "/slow", 503, _) = $0 { true } else { false } })
            #expect(events.all.count == 1)
            await client.close()
        }

        @Test(arguments: [(Duration?.none, Duration.seconds(1)), (.milliseconds(500), .milliseconds(500))])
        func `a connection that has said goodbye ends after a second, or its deadline if that is shorter, although its client stays`(
            deadline: Duration?,
            rest: Duration
        ) async throws {
            let clock = Moved()
            let (arrived, release) = (Async.Gate(), Async.Gate())
            var responder = Self.waiting(arrived, until: release, on: clock)
            responder.deadline = deadline
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            await arrived.wait()
            client.served.shutdown.request()
            try await client.read { $0.goaway != nil }
            client.isGreedy = false
            try await client.settled()
            release.open()
            #expect(try await client.answer(on: id).text == "whole answer")
            try await client.read { _ in false }
            await clock.awaits(rest, times: deadline == nil ? 1 : 2)
            await clock.advance(by: rest)
            await client.served.task.value
            await client.close()
        }

        @Test
        func `a stop ends an idle connection after a second, although its client stays`() async throws {
            let clock = Moved()
            var responder = Self.limited { _ in }
            responder.clock = clock
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            _ = try await client.answer(on: id)
            try await client.settled()
            await clock.awaits(75)
            client.served.shutdown.request()
            try await client.read { _ in false }
            await clock.awaits(1)
            await clock.advance(1)
            await client.served.task.value
            await client.close()
        }

        @Test
        func `a connection ends only after the function of each of its streams`() async throws {
            let (arrived, release, ended) = (Async.Gate(), Async.Gate(), Async.Gate())
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    arrived.open()
                    await release.wait()
                    for _ in 0..<1_000 { await Task {}.value }
                    ended.open()
                    return plain("late")
                }
            )
            var client = try Multiplexed(by: responder)
            _ = try await client.ask("/")
            await arrived.wait()
            client.served.task.cancel()
            await #expect(throws: Stream.Memory.Failure.self) { try await client.read { _ in false } }
            release.open()
            await client.served.task.value
            #expect(ended.isOpen)
            await client.close()
        }

        @Test
        func `a connection that is cancelled while it is asked to stop ends`() async throws {
            for _ in 0..<2_000 {
                var client = try Multiplexed(by: Self.limited { _ in })
                let id = try await client.ask("/")
                _ = try await client.answer(on: id)
                let (task, shutdown) = (client.served.task, client.served.shutdown)
                async let stopped = shutdown.request()
                task.cancel()
                _ = await stopped
                await client.close()
            }
        }
    }
#endif
