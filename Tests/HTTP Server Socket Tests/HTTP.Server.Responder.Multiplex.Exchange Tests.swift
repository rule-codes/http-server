#if Socket && !os(Windows)
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Testing

    @Suite struct `HTTP.Server.Responder.Multiplex.Exchange Tests` {
        static func failure(of body: HTTP.Server.Body?) async -> HTTP.Server.Body.Error? {
            do throws(HTTP.Server.Body.Error) { _ = try await `HTTP.Server.Responder.Multiplex Tests`.read(body) } catch { return error }
            return nil
        }

        static func failing(twice failures: Async.Promise<[HTTP.Server.Body.Error?]>, limit: Int = 1_024) -> HTTP.Server.Responder {
            HTTP.Server.Responder(
                limit: { _ in limit },
                log: { _ in },
                arriving: { request in
                    let first = await failure(of: request.content)
                    failures.fulfill([first, await failure(of: request.content)])
                    return .whole(plain("read"))
                }
            )
        }

        @Test
        func `a content stated longer than any count gets 413 before it comes`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            let id = try await client.ask("POST", "/", [("content-length", "\(UInt64.max)")], end: .open)
            #expect(try await client.answer(on: id).status == "413")
            await client.close()
        }

        @Test
        func `a content of exactly the limit is taken whole`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(limit: { _ in 8 }, log: { _ in }, answer: { plain("got \(($0.content ?? []).count)") }))
            let id = try await client.ask("POST", "/", [("content-length", "8")], end: .open)
            try await client.send("four", on: id)
            try await client.send("more", on: id, end: .ended)
            #expect(try await client.answer(on: id).text == "got 8")
            await client.close()
        }

        @Test(arguments: [
            ([], [("sum", "4")], HTTP2.Stream.End.open),
            ([], [("connection", "close")], .ended),
            ([("content-length", "5")], [("sum", "4")], .ended),
        ])
        func `a second field section that does not end the request, holds a forbidden field or ends it too short is refused, and the connection goes on`(
            fields: [(String, String)],
            trailers: [(String, String)],
            end: HTTP2.Stream.End
        ) async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            let id = try await client.ask("POST", "/", fields, end: .open)
            try await client.send("four", on: id)
            try client.engine.send(trailers.map { .init(HTTP2.Field(name: $0.0, value: $0.1)) }, on: id, end: end)
            try await client.flush()
            #expect(try await client.answer(on: id).reset == .protocol)
            let next = try await client.ask("/")
            #expect(try await client.answer(on: next).text == "here")
            await client.close()
        }

        @Test
        func `the trailers of a body are unknown until it has ended`() async throws {
            let clock = Moved()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    let before = request.content?.trailers?.count
                    _ = await Self.failure(of: request.content)
                    return .whole(plain("\(before ?? -1) then \(request.content?.trailers?.count ?? -1)"))
                }
            )
            responder.clock = clock
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(20)
            try client.engine.send([.init(HTTP2.Field(name: "sum", value: "4"))], on: id, end: .ended)
            try await client.flush()
            #expect(try await client.answer(on: id).text == "-1 then 1")
            await client.close()
        }

        @Test
        func `a body over the limit fails the same way when it is read again`() async throws {
            let failures = Async.Promise<[HTTP.Server.Body.Error?]>()
            var client = try Multiplexed(by: Self.failing(twice: failures, limit: 8))
            let id = try await client.ask("POST", "/", end: .open)
            try await client.send("more than eight", on: id)
            #expect(try await client.answer(on: id).status == "413")
            #expect(await failures.value() == [.tooLong(limit: 8), .tooLong(limit: 8)])
            await client.close()
        }

        @Test
        func `a body that stopped for too long fails the same way when it is read again`() async throws {
            let clock = Moved()
            let failures = Async.Promise<[HTTP.Server.Body.Error?]>()
            var responder = Self.failing(twice: failures)
            responder.clock = clock
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(20)
            await clock.advance(20)
            #expect(try await client.answer(on: id).status == "408")
            #expect(await failures.value() == [.broken, .broken])
            await client.close()
        }

        @Test
        func `a body of a few bytes every ten seconds gets 408 after twenty seconds`() async throws {
            let clock = Moved()
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })
            responder.clock = clock
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(20)
            await clock.advance(10)
            try await client.send("abcd", on: id)
            await clock.awaits(20)
            await clock.advance(9)
            try await client.settled()
            let early = client.streams[id]
            #expect(early?.isOver == false)
            await clock.advance(1)
            #expect(try await client.answer(on: id).status == "408")
            await client.close()
        }

        @Test
        func `a reset ends the read that waits for the body as cancelled`() async throws {
            let clock = Moved()
            let failures = Async.Promise<[HTTP.Server.Body.Error?]>()
            var responder = Self.failing(twice: failures)
            responder.clock = clock
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(20)
            try client.engine.reset(id, .cancel)
            try await client.flush()
            #expect(await failures.value() == [.cancelled, .cancelled])
            await client.close()
        }

        @Test
        func `a reset closes a body that a task of its own still reads`() async throws {
            let clock = Moved()
            let failure = Async.Promise<HTTP.Server.Body.Error?>()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    Task { failure.fulfill(await Self.failure(of: request.content)) }
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return .whole(plain("never"))
                }
            )
            responder.clock = clock
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            await clock.awaits(20)
            try client.engine.reset(id, .cancel)
            try await client.flush()
            #expect(await failure.value() == .closed)
            await client.close()
        }

        @Test(arguments: [HTTP2.Error.Code.protocol, .flowControl])
        func `a stream with more content than it stated, or a window past the largest, is reset and its function cancelled`(code: HTTP2.Error.Code) async throws {
            let (arrived, cancelled) = (Async.Gate(), Async.Gate())
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    guard request.method == .post else { return .whole(plain("here")) }
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    cancelled.open()
                    return .whole(plain("never"))
                }
            )
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", [("content-length", "2")], end: .open)
            await arrived.wait()
            if code == .protocol {
                try await client.send("four", on: id)
            } else {
                let increment = try #require(HTTP2.Frame.Window.Increment(rawValue: 0x7FFF_FFFF))
                try await client.write(.window(.init(stream: id, increment: increment)))
            }
            #expect(try await client.answer(on: id).reset == code)
            await cancelled.wait()
            let next = try await client.ask("/")
            #expect(try await client.answer(on: next).text == "here")
            await client.close()
        }

        @Test
        func `a body kept past its answer is closed`() async throws {
            let kept = Async.Promise<HTTP.Server.Body>()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    if let body = request.content { kept.fulfill(body) }
                    return .whole(plain("early"))
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            try await client.read { $0.streams[id]?.reset != nil }
            #expect(await Self.failure(of: await kept.value()) == .closed)
            await client.close()
        }

        @Test
        func `an answer whose source reads the body sends no 100 after its head`() async throws {
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    let body = request.content ?? HTTP.Server.Body { nil }
                    return .streamed(.init(status: .ok, content: body))
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", [("expect", "100-continue")], end: .open)
            try await client.read { $0.streams[id]?.status != nil }
            try await client.settled()
            try await client.send("four", on: id, end: .ended)
            let answer = try await client.answer(on: id)
            #expect(answer.heads.map { $0[":status"] } == ["200"])
            #expect(answer.text == "four")
            await client.close()
        }

        @Test
        func `a request that names no host gets 400`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            let id = try await client.ask([(":method", "GET"), (":scheme", "https"), (":path", "/")])
            #expect(try await client.answer(on: id).status == "400")
            await client.close()
        }
    }
#endif
