#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Socket
    import Socket_Event
    import Stream
    import Testing

    @Suite struct `HTTP.Server.Responder.Multiplex Tests` {
        static let letter = Byte(bitPattern: 97)

        static func chunked(
            _ chunks: AsyncStream<[Byte]>,
            _ headers: IETF.RFC.`9110`.Message.Headers = [],
            trailers: IETF.RFC.`9110`.Message.Trailers = []
        ) -> HTTP.Server.Answer {
            .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, headers: headers, content: chunks, trailers: trailers))
        }

        static func field(_ name: String, _ value: String) -> IETF.RFC.`9110`.Field {
            .init(name: .init(unchecked: name), value: .init(unchecked: value))
        }

        static func read(_ body: HTTP.Server.Body?) async throws(HTTP.Server.Body.Error) -> [Byte] {
            var bytes: [Byte] = []
            if let body { for try await piece in body { bytes += piece } }
            return bytes
        }

        @Test(arguments: `HTTP.Server.Responder Tests`.told.indices)
        func `each form of the function answers over HTTP2 and reads its version and the layer beneath`(form: Int) async throws {
            var client = try Multiplexed(by: `HTTP.Server.Responder Tests`.told[form], below: Certificate(name: "ada"))
            let id = try await client.ask("/")
            let answer = try await client.answer(on: id)
            #expect(answer.status == "200")
            #expect(answer.text == "ada over 2.0.")
            #expect(answer.heads.first?["content-length"] == "13")
            #expect(answer.isWhole && answer.reset == nil)
            await client.close()
        }

        @Test
        func `the function gets the same request as over HTTP1`() async throws {
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { request in
                    let content = String(decoding: request.content ?? [], as: UTF8.self)
                    return plain("\(request.method) \(request.target.reference ?? "") \(request.headers[.host].map(\.text)) \(request.headers[.cookie].map(\.text)) \(content).")
                }
            )
            var served = Served(by: responder)
            try await served.send("POST /a?b=c HTTP/1.1\r\nHost: localhost\r\nCookie: a=1; b=2\r\nContent-Length: 4\r\n\r\nbody")
            let one = try await served.read(until: "body.")
            await served.client.close()
            await served.task.value
            var client = try Multiplexed(by: responder)
            let fields = [("host", "localhost"), ("cookie", "a=1"), ("cookie", "b=2"), ("content-length", "4"), ("content-type", "text/plain")]
            let id = try await client.ask("POST", "/a?b=c", fields, end: .open)
            try await client.send("body", on: id, end: .ended)
            let two = try await client.answer(on: id)
            #expect(two.text == #"POST /a?b=c ["localhost"] ["a=1; b=2"] body."#)
            #expect(one.hasSuffix(two.text))
            await client.close()
        }

        @Test
        func `requests on one connection run at once, each in its own task`() async throws {
            let second = Async.Gate()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { request in
                    if request.target.reference == "/first" { await second.wait() } else { second.open() }
                    return plain(request.target.reference ?? "")
                }
            )
            var client = try Multiplexed(by: responder)
            let first = try await client.ask("/first")
            let last = try await client.ask("/second")
            #expect(try await client.answer(on: first).text == "/first")
            #expect(try await client.answer(on: last).text == "/second")
            await client.close()
        }

        @Test
        func `a reset cancels the task of its stream and no other`() async throws {
            let (arrived, cancelled, release) = (Async.Gate(), Async.Gate(), Async.Gate())
            var responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { request in
                    guard request.target.reference == "/reset" else {
                        await release.wait()
                        return plain(Task.isCancelled ? "cancelled" : "whole")
                    }
                    arrived.open()
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    cancelled.open()
                    return plain("never")
                }
            )
            responder.deadline = nil
            var client = try Multiplexed(by: responder)
            let other = try await client.ask("/other")
            let reset = try await client.ask("/reset")
            await arrived.wait()
            try client.engine.reset(reset, .cancel)
            try await client.flush()
            await cancelled.wait()
            release.open()
            #expect(try await client.answer(on: other).text == "whole")
            await client.close()
        }

        @Test
        func `a request body waits for the function that reads it, and another stream goes on`() async throws {
            let release = Async.Gate()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    guard request.method == .post else { return .whole(plain("other")) }
                    await release.wait()
                    do throws(HTTP.Server.Body.Error) { return .whole(plain("\(try await Self.read(request.content).count)")) } catch { return .whole(plain("\(error)")) }
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            var rest = [Byte](repeating: Self.letter, count: 200_000)[...]
            try client.engine.send(&rest, on: id, end: .ended)
            try await client.flush()
            #expect(rest.count == 200_000 - 65_535)
            let other = try await client.ask("/other")
            #expect(try await client.answer(on: other).text == "other")
            let seen1 = client.engine.sendingWindow(of: id)
            #expect(seen1?.available == 0)
            release.open()
            while !rest.isEmpty {
                try await client.read { ($0.engine.sendingWindow(of: id)?.available ?? 1) > 0 }
                try client.engine.send(&rest, on: id, end: .ended)
                try await client.flush()
            }
            #expect(try await client.answer(on: id).text == "200000")
            await client.close()
        }

        @Test
        func `the window of the connection is shared by its streams and opens as each is read`() async throws {
            let release = Async.Gate()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    await release.wait()
                    do throws(HTTP.Server.Body.Error) { return .whole(plain("\(try await Self.read(request.content).count)")) } catch { return .whole(plain("\(error)")) }
                }
            )
            responder.multiplexing.widening = nil
            var client = try Multiplexed(by: responder)
            let first = try await client.ask("POST", "/", end: .open)
            let second = try await client.ask("POST", "/", end: .open)
            try await client.send(String(repeating: "a", count: 40_000), on: first, end: .ended)
            var rest = [Byte](repeating: Self.letter, count: 40_000)[...]
            try client.engine.send(&rest, on: second, end: .ended)
            try await client.flush()
            #expect(rest.count == 80_000 - 65_535)
            release.open()
            try await client.read { ($0.engine.sendingWindow(of: .connection)?.available ?? 0) > 20_000 }
            try client.engine.send(&rest, on: second, end: .ended)
            try await client.flush()
            #expect(try await client.answer(on: first).text == "40000")
            #expect(try await client.answer(on: second).text == "40000")
            await client.close()
        }

        @Test
        func `a window opens again once half of it is read, and never further than it was`() async throws {
            var responder = HTTP.Server.Responder(limit: { _ in 1_000_000 }, log: { _ in }, answer: { request in plain("\(request.content?.count ?? 0)") })
            responder.multiplexing.widening = HTTP2.Frame.Window.Increment(rawValue: 1)
            responder.multiplexing.settings.initialWindowSize = 65_536
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            let half = String(repeating: "a", count: 32_768)
            try await client.read { $0.engine.sendingWindow(of: .connection)?.available == 65_536 && $0.engine.sendingWindow(of: id)?.available == 65_536 }
            for end in [HTTP2.Stream.End.open, .open, .ended] {
                try await client.send(half, on: id, end: end)
                try await client.read { ($0.engine.sendingWindow(of: .connection)?.available ?? 0) >= 65_536 }
                let window = client.engine.sendingWindow(of: .connection)
                #expect(window?.available == 65_536)
            }
            #expect(try await client.answer(on: id).text == "98304")
            await client.close()
        }

        @Test(arguments: [true, false])
        func `content that was refused, or that nobody read before its reset, opens the window of the connection again`(isRefused: Bool) async throws {
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { _ in
                    for await _ in AsyncStream<Never>.makeStream().stream {}
                    return .whole(plain("never"))
                }
            )
            responder.deadline = nil
            responder.multiplexing.widening = nil
            var client = try Multiplexed(by: responder)
            for _ in 0..<5 {
                let id = try await client.ask("POST", "/", isRefused ? [("content-length", "1")] : [], end: .open)
                try await client.send(String(repeating: "a", count: 16_000), on: id)
                if !isRefused { try client.engine.reset(id, .cancel) }
                try await client.settled()
            }
            let window = client.engine.sendingWindow(of: .connection)
            #expect((window?.available ?? 0) >= 32_768)
            await client.close()
        }

        @Test
        func `the padding of a body counts for its windows and opens them again`() async throws {
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { request in plain("\(request.content?.count ?? 0)") })
            responder.multiplexing.widening = nil
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", end: .open)
            for _ in 0..<2 {
                for _ in 0..<150 { try await client.write(.data(.init(stream: id, bytes: [Self.letter], padding: .init(rawValue: 255)))) }
                try await client.settled()
            }
            try await client.send("", on: id, end: .ended)
            #expect(try await client.answer(on: id).text == "300")
            await client.close()
        }

        @Test
        func `an answer waits for the window of its reader, and another stream goes on`() async throws {
            let large = String(repeating: "a", count: 150_000)
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { request in plain(request.target.reference == "/large" ? large : "small") })
            var settings = HTTP2.Settings()
            settings.initialWindowSize = 10_000
            var client = try Multiplexed(by: responder, settings: settings)
            client.isGreedy = false
            let id = try await client.ask("/large")
            try await client.read { ($0.streams[id]?.body.count ?? 0) >= 10_000 }
            let small = try await client.ask("/small")
            #expect(try await client.answer(on: small).text == "small")
            try await client.settled()
            let seen2 = client.streams[id]
            #expect(seen2?.body.count == 10_000)
            client.isGreedy = true
            try client.credit(10_000, on: id)
            try await client.flush()
            #expect(try await client.answer(on: id).text == large)
            await client.close()
        }

        @Test
        func `the source of a streamed answer waits for the window of its reader and ends when it resets`() async throws {
            let (asked, ended) = (AsyncStream<Int>.makeStream(), Async.Gate())
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    let leaving = Leaving(gate: ended)
                    return Self.chunked(
                        AsyncStream {
                            withExtendedLifetime(leaving) { _ = asked.continuation.yield(1) }
                            return [Byte](repeating: Self.letter, count: 10_000)
                        }
                    )
                }
            )
            var client = try Multiplexed(by: responder)
            client.isGreedy = false
            let id = try await client.ask("/")
            try await client.read { ($0.streams[id]?.body.count ?? 0) >= 65_535 }
            try await client.settled()
            asked.continuation.finish()
            #expect(await asked.stream.reduce(0, +) == 7)
            try client.engine.reset(id, .cancel)
            try await client.flush()
            await ended.wait()
            await client.close()
        }

        @Test
        func `the settings the caller states are what the client is told`() async throws {
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })
            responder.multiplexing.settings.maximumFrameSize = try #require(HTTP2.Frame.Size(rawValue: 32_768))
            responder.multiplexing.settings.initialWindowSize = 100_000
            responder.multiplexing.settings.maximumConcurrentStreams = 7
            responder.multiplexing.settings.maximumHeaderListSize = 5_000
            responder.multiplexing.widening = HTTP2.Frame.Window.Increment(rawValue: 300_000)
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            _ = try await client.answer(on: id)
            let seen3 = client.engine.remote
            #expect(seen3.maximumFrameSize.rawValue == 32_768)
            let seen4 = client.engine.remote
            #expect(seen4.initialWindowSize == 100_000)
            let seen5 = client.engine.remote
            #expect(seen5.maximumConcurrentStreams == 7)
            let seen6 = client.engine.remote
            #expect(seen6.maximumHeaderListSize == 5_000)
            let seen7 = client.engine.sendingWindow(of: .connection)
            #expect(seen7?.available == 365_535)
            await client.close()
        }

        @Test
        func `trailers go in both directions`() async throws {
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    do throws(HTTP.Server.Body.Error) { _ = try await Self.read(request.content) } catch { return .whole(plain("\(error)")) }
                    let sum = request.content?.trailers?.first { $0.name == .init(unchecked: "sum") }
                    let (chunks, feed) = AsyncStream<[Byte]>.makeStream()
                    feed.yield([Byte](utf8: "read"))
                    feed.finish()
                    return Self.chunked(chunks, trailers: [Self.field("Told", sum?.value.text ?? "nothing")])
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", [("trailer", "sum")], end: .open)
            try await client.send("four", on: id)
            try client.engine.send([.init(HTTP2.Field(name: "sum", value: "4"))], on: id, end: .ended)
            try await client.flush()
            let answer = try await client.answer(on: id)
            #expect(answer.text == "read")
            #expect(answer.heads.last == ["told": "4"])
            #expect(answer.isWhole)
            await client.close()
        }

        @Test
        func `a whole answer carries its trailers`() async throws {
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in .init(status: .ok, content: [Byte](utf8: "here"), trailers: [Self.field("Sum", "4")]) as IETF.RFC.`9110`.Message.Response<[Byte]> }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            let answer = try await client.answer(on: id)
            #expect(answer.text == "here")
            #expect(answer.heads.last == ["sum": "4"])
            await client.close()
        }

        @Test(arguments: [
            [("connection", "close")], [("transfer-encoding", "chunked")], [("keep-alive", "1")], [("upgrade", "h2c")], [("proxy-connection", "close")],
            [("te", "gzip")], [("Accept", "a")], [(":status", "200")], [("content-length", "4")], [("host", "elsewhere")],
        ])
        func `a request with a field that HTTP2 forbids is refused, and the connection goes on`(fields: [(String, String)]) async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            let id = try await client.ask("/", fields)
            #expect(try await client.answer(on: id).reset == .protocol)
            let next = try await client.ask("/")
            #expect(try await client.answer(on: next).text == "here")
            await client.close()
        }

        @Test
        func `the fields that HTTP2 forbids are left out of an answer`() async throws {
            let headers: IETF.RFC.`9110`.Message.Headers = [
                Self.field("Connection", "close, X-Hop"), Self.field("Keep-Alive", "timeout=5"), Self.field("X-Hop", "1"),
                Self.field("Transfer-Encoding", "chunked"), Self.field("Upgrade", "h2c"), Self.field("X-Kept", "1"),
            ]
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in .init(status: .ok, headers: headers, content: [Byte](utf8: "here")) as IETF.RFC.`9110`.Message.Response<[Byte]> })
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).heads == [[":status": "200", "x-kept": "1", "content-length": "4"]])
            await client.close()
        }

        @Test
        func `an answer whose source fails resets its stream and leaves the others alone`() async throws {
            let events = HTTP.Server.Event.Log()
            let broken = Async.Gate()
            let responder = HTTP.Server.Responder(
                log: events.log,
                answer: { request in
                    guard request.target.reference == "/broken" else {
                        await broken.wait()
                        return .whole(plain("whole"))
                    }
                    return .streamed(.init(status: .ok, content: `HTTP.Server.Answer.Chunks Tests`.source(["one"], failing: true)))
                }
            )
            var client = try Multiplexed(by: responder)
            let other = try await client.ask("/other")
            let id = try await client.ask("/broken")
            let answer = try await client.answer(on: id)
            #expect(answer.status == "200")
            #expect(answer.reset == .internal)
            #expect(!answer.isWhole)
            broken.open()
            #expect(try await client.answer(on: other).text == "whole")
            #expect(events.all.contains { if case .cut("GET", "/broken", _, _) = $0 { true } else { false } })
            await client.close()
        }

        @Test(arguments: [("4", "four", true), ("5", "four", false), ("3", "four", false)])
        func `a streamed answer keeps to its stated length`(stated: String, sent: String, isWhole: Bool) async throws {
            let responder = HTTP.Server.Responder(
                log: { _ in },
                answer: { _ in
                    .streamed(.init(status: .ok, headers: [Self.field("Content-Length", stated)], content: `HTTP.Server.Answer.Chunks Tests`.source([sent])))
                }
            )
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            let answer = try await client.answer(on: id)
            #expect(answer.isWhole == isWhole)
            #expect(answer.heads.first?["content-length"] == stated)
            await client.close()
        }

        @Test
        func `an answer to HEAD has the length and no content`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }))
            let id = try await client.ask("HEAD", "/")
            let answer = try await client.answer(on: id)
            #expect(answer.heads.first?["content-length"] == "4")
            #expect(answer.body.isEmpty)
            #expect(answer.isWhole)
            await client.close()
        }

        @Test
        func `an answer that HTTP2 cannot carry becomes 500`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(log: events.log, answer: { _ in .init(status: .ok, headers: [Self.field("X", "a\nb")]) as IETF.RFC.`9110`.Message.Response<[Byte]> })
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).status == "500")
            #expect(events.all.contains(.unwritable(method: "GET", path: "/")))
            await client.close()
        }

        @Test
        func `a client that waits for 100 is told to go on when the function reads`() async throws {
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { request in plain("\(request.content?.count ?? 0)") })
            var client = try Multiplexed(by: responder)
            let id = try await client.ask("POST", "/", [("expect", "100-continue")], end: .open)
            try await client.read { !($0.streams[id]?.heads.isEmpty ?? true) }
            let seen8 = client.streams[id]
            #expect(seen8?.heads == [[":status": "100"]])
            try await client.send("four", on: id, end: .ended)
            #expect(try await client.answer(on: id).text == "4")
            await client.close()
        }

        @Test
        func `a 100 that still waits behind another answer goes out before the answer of its own stream`() async throws {
            let clock = Moved()
            let large = String(repeating: "a", count: 60_000)
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { request in plain(request.method == .get ? large : "\(request.content?.count ?? 0)") })
            responder.clock = clock
            responder.deadline = nil
            responder.limits.write = .seconds(50)
            var client = try Multiplexed(by: responder, capacity: 1_024)
            let first = try await client.ask("/")
            try await client.read { !($0.streams[first]?.body.isEmpty ?? true) }
            let id = try await client.ask("POST", "/", [("expect", "100-continue")], end: .open)
            await clock.awaits(20)
            await clock.advance(1)
            try await client.send("four", on: id, end: .ended)
            await clock.awaits(51)
            let answer = try await client.answer(on: id)
            #expect(answer.heads.map { $0[":status"] } == ["100", "200"])
            #expect(answer.text == "4")
            #expect(try await client.answer(on: first).text == large)
            await client.close()
        }

        @Test
        func `an answer that fits one write takes one write`() async throws {
            let closes = Closes()
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") }), counting: closes)
            try await client.settled()
            let before = closes.writes
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).text == "here")
            #expect(closes.writes == before + 1)
            await client.close()
        }

        @Test
        func `a function that answers before the body has come ends the stream without an error`() async throws {
            var client = try Multiplexed(by: HTTP.Server.Responder(log: { _ in }, arriving: { _ in .whole(plain("early")) }))
            let id = try await client.ask("POST", "/", end: .open)
            try await client.read { $0.streams[id]?.reset != nil }
            let seen9 = client.streams[id]
            #expect(seen9?.text == "early")
            let seen10 = client.streams[id]
            #expect(seen10?.reset == HTTP2.Error.Code.none)
            await client.close()
        }

        @Test
        func `a tunnel is refused with the code that asks for HTTP1`() async throws {
            let events = HTTP.Server.Event.Log()
            var client = try Multiplexed(by: HTTP.Server.Responder(log: events.log, switching: switching))
            let id = try await client.ask([(":method", "CONNECT"), (":authority", "example.com:443")], end: .open)
            #expect(try await client.answer(on: id).reset == .http11Required)
            #expect(events.all.count == 1)
            #expect(events.all.contains { if case .unwritable("CONNECT", _) = $0 { true } else { false } })
            await client.close()
        }

        @Test
        func `HTTP2 without encryption is spoken only where the caller asks for it, beside HTTP1`() async throws {
            var responder = HTTP.Server.Responder(log: { _ in }, answer: { _, facts in .whole(plain(Certificate.line(facts))) })
            for preface in [HTTP.Server.Responder.Multiplexing.Preface.refused, .accepted] {
                responder.multiplexing.preface = preface
                var served = Served(by: responder)
                try await served.send("POST / HTTP/1.1\r\nHost: localhost\r\nContent-Length: 0\r\n\r\n")
                #expect(try await served.read(until: "1.1.").hasPrefix("HTTP/1.1 200"))
                await served.client.close()
                await served.task.value
            }
            let accepting = responder
            var client = try Multiplexed(by: responder)
            client.served = Served(capacity: 65_536) { await accepting.converse(over: $0) }
            let id = try await client.ask("/")
            #expect(try await client.answer(on: id).text == "nobody over 2.0.")
            await client.close()
            responder.multiplexing.preface = .refused
            var refusing = Served(by: responder)
            try await refusing.send("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n")
            #expect(try await refusing.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 4"))
            await refusing.client.close()
            await refusing.task.value
        }

        @Test
        func `a socket a caller accepted itself is spoken to over HTTP2 until it ends, inside a frame too`() async throws {
            let listener = try await Socket.Listener(on: .ipv4(.loopback(port: 0)), io: .platform())
            let port = try #require(`HTTP.Server.Responder Tests`.port(try listener.address))
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            var engine = try HTTP2.Connection(role: .client)
            let request = [(":method", "GET"), (":scheme", "http"), (":authority", "localhost"), (":path", "/")]
            _ = try engine.open(request.map { .init(HTTP2.Field(name: $0.0, value: $0.1)) }, end: .ended)
            client.send(engine.takeOutput().map(\.bitPattern))
            let responder = HTTP.Server.Responder(log: { _ in }, answer: { _, facts in .whole(plain(Certificate.line(facts))) })
            async let answer: Swift.String = {
                let answered = await client.read(until: "over 2.0.")
                client.send([0, 0, 1])
                client.finish()
                return answered
            }()
            let accepted = try await listener.accept()
            await responder.converse(multiplexing: accepted.connection, below: Certificate(name: "ada"))
            #expect(await answer.hasSuffix("ada over 2.0."))
            await listener.close()
        }
    }
#endif
