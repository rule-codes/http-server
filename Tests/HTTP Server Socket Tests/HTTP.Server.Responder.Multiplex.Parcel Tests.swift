#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Testing

    @Suite struct `HTTP.Server.Responder.Multiplex.Parcel Tests` {
        typealias Whole = IETF.RFC.`9110`.Message.Response<[Byte]>

        static func field(_ name: String, _ value: String) -> IETF.RFC.`9110`.Field {
            `HTTP.Server.Responder.Multiplex Tests`.field(name, value)
        }

        static func responder(_ events: HTTP.Server.Event.Log, isStreamed: Bool, _ answer: @escaping @Sendable () -> Whole) -> HTTP.Server.Responder {
            HTTP.Server.Responder(
                log: events.log,
                answer: { _ in
                    let whole = answer()
                    guard isStreamed else { return .whole(whole) }
                    let chunks = whole.content.map { `HTTP.Server.Answer.Chunks Tests`.source([String(decoding: $0, as: UTF8.self)]) }
                    return .streamed(.init(status: whole.status, headers: whole.headers, content: chunks, trailers: whole.trailers))
                }
            )
        }

        @Test(
            arguments: [
                Whole(status: IETF.RFC.`9110`.Status(103)),
                Whole(status: .ok, headers: [field("X", "a\nb")]),
                Whole(status: .ok, headers: [field("Content-Length", "four")], content: [Byte](utf8: "here")),
                Whole(status: .ok, content: [Byte](utf8: "here"), trailers: [field("X", "a\nb")]),
            ],
            [false, true]
        )
        func `an answer that HTTP2 cannot carry becomes 500, whole or streamed`(answer: Whole, isStreamed: Bool) async throws {
            let events = HTTP.Server.Event.Log()
            var client = try Multiplexed(by: Self.responder(events, isStreamed: isStreamed) { answer })
            let id = try await client.ask("/")
            let answered = try await client.answer(on: id)
            #expect(answered.heads.map { $0[":status"] } == ["500"])
            #expect(answered.isWhole)
            #expect(events.all.contains(.unwritable(method: "GET", path: "/")))
            await client.close()
        }

        @Test(arguments: [("Transfer-Encoding", "gzip, chunked"), ("Content-Length", "5")])
        func `a whole answer in another transfer coding or of another length than stated becomes 500`(name: String, value: String) async throws {
            let responder = Self.responder(HTTP.Server.Event.Log(), isStreamed: false) { Whole(status: .ok, headers: [Self.field(name, value)], content: [Byte](utf8: "here")) }
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).status == "500")
            await client.close()
        }

        @Test
        func `a streamed answer to HEAD is its head alone`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = Self.responder(events, isStreamed: true) { Whole(status: .ok, headers: [Self.field("Content-Length", "4")], content: [Byte](utf8: "here")) }
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("HEAD", "/")
            let answer = try await client.answer(on: id)
            #expect(answer.isWhole)
            #expect(answer.heads.count == 1)
            #expect(answer.heads.first?["content-length"] == "4")
            #expect(answer.body.isEmpty)
            #expect(events.all.count == 1)
            #expect(events.all.contains { if case .answered("HEAD", "/", 200, _) = $0 { true } else { false } })
            await client.close()
        }

        @Test
        func `an answer that opens a tunnel states no length and has no content`() async throws {
            var client = try Multiplexed(by: Self.responder(HTTP.Server.Event.Log(), isStreamed: false) { plain("here") })
            let id = try await client.ask([(":method", "CONNECT"), (":authority", "example.com:443")])
            let answer = try await client.answer(on: id)
            #expect(answer.heads == [[":status": "200", "content-type": "text/plain"]])
            #expect(answer.body.isEmpty)
            await client.close()
        }

        @Test(arguments: HTTP2.Source.allCases)
        func `a source that goes on, ends or fails after its reader has gone is dropped without a word`(source: HTTP2.Source) async throws {
            let events = HTTP.Server.Event.Log()
            let dropped = Async.Gate()
            let responder = HTTP.Server.Responder(
                log: events.log,
                answer: { request in
                    guard request.target.reference == "/left" else { return .whole(plain("next")) }
                    return .streamed(.init(status: .ok, content: source.chunks(dropped)))
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/left")
            try await client.read { $0.streams[id]?.text == "one" }
            try client.engine.reset(id, .cancel)
            try await client.flush()
            await dropped.wait()
            let next = try await client.ask("/next")
            #expect(try await client.answer(on: next).text == "next")
            await client.close()
            #expect(!events.all.contains { if case .cut = $0 { true } else { false } })
        }

        @Test
        func `an answer whose reader leaves while it waits for a window is dropped without a word`() async throws {
            let events = HTTP.Server.Event.Log()
            var settings = HTTP2.Settings()
            settings.initialWindowSize = 0
            var client = try Multiplexed(by: Self.responder(events, isStreamed: false) { plain("here") }, settings: settings)
            let id = try await client.ask("/left")
            try await client.read { $0.streams[id]?.status != nil }
            try client.engine.reset(id, .cancel)
            let next = try await client.ask("HEAD", "/next")
            #expect(try await client.answer(on: next).status == "200")
            await client.close()
            #expect(events.all.count == 1)
            #expect(events.all.contains { if case .answered("HEAD", "/next", 200, _) = $0 { true } else { false } })
        }
    }

    extension HTTP2 {
        enum Source: CaseIterable {
            case going
            case ending
            case failing
        }
    }

    extension HTTP2.Source {
        func chunks(_ dropped: Async.Gate) -> Chunks {
            Chunks(source: self, leaving: Leaving(gate: dropped))
        }

        struct Chunks: AsyncSequence, Sendable {
            let source: HTTP2.Source

            let leaving: Leaving

            func makeAsyncIterator() -> Iterator { Iterator(chunks: self) }
        }
    }

    extension HTTP2.Source.Chunks {
        struct Iterator: AsyncIteratorProtocol {
            let chunks: HTTP2.Source.Chunks

            var isFirst = true

            mutating func next() async throws(`HTTP.Server.Answer.Chunks Tests`.Broken) -> [Byte]? {
                if isFirst {
                    isFirst = false
                    return [Byte](utf8: "one")
                }
                for await _ in AsyncStream<Never>.makeStream().stream {}
                switch chunks.source {
                case .going: return [Byte](utf8: "two")
                case .ending: return nil
                case .failing: throw .midway
                }
            }
        }
    }
#endif
