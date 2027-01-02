#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Kernel_Event
    import Stream
    import Stream_Test_Support
    import Synchronization
    import Standard_Library_Extensions_Test_Support
    import Testing

    extension HTTP.Server.Client {
        func push(_ bytes: [UInt8]) async -> Int {
            var sent = 0
            while sent < bytes.count {
                let count =
                    await awaiting(.write) {
                        let count = bytes[sent...].withUnsafeBytes { unsafe Self.offer(descriptor, $0) }
                        return count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) ? nil : count
                    } ?? -1
                if count <= 0 { break }
                sent += count
            }
            return sent
        }

        static func offer(_ descriptor: Int32, _ bytes: UnsafeRawBufferPointer) -> Int {
            #if canImport(Darwin)
                let flags = fcntl(descriptor, F_GETFL)
                _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
                defer { _ = fcntl(descriptor, F_SETFL, flags) }
                return unsafe Darwin.send(descriptor, bytes.baseAddress, bytes.count, 0)
            #else
                return unsafe Glibc.send(descriptor, bytes.baseAddress, bytes.count, Int32(MSG_DONTWAIT | MSG_NOSIGNAL))
            #endif
        }
    }

    @Suite(.hang, .bug("https://github.com/rule-codes/Issues/issues/435")) struct `HTTP.Server.Responder.Arrival Tests` {
        typealias Request = IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>

        static func push(_ bytes: [UInt8], from client: HTTP.Server.Client, untilStalledFor window: Duration) async -> Int {
            var sent = 0
            let clock = ContinuousClock()
            var moved = clock.now
            while sent < bytes.count, clock.now - moved < window {
                let count = bytes[sent...].withUnsafeBytes { unsafe HTTP.Server.Client.offer(client.descriptor, $0) }
                if count > 0 {
                    sent += count
                    moved = clock.now
                } else {
                    guard errno == EAGAIN || errno == EWOULDBLOCK else { break }
                    do { try await Task.sleep(for: .milliseconds(5)) } catch { break }
                }
            }
            return sent
        }

        static func serving<Value>(
            limit: Int = 1 << 20,
            deadline: Duration = .seconds(30),
            events: HTTP.Server.Event.Log = HTTP.Server.Event.Log(),
            clock: Moved? = nil,
            _ answer: @escaping @Sendable (Request) async -> HTTP.Server.Answer,
            to use: (HTTP.Server.Client) async throws -> Value
        ) async throws -> Value {
            var responder = HTTP.Server.Responder(limit: { _ in limit }, deadline: deadline, log: events.log, arriving: answer)
            if let clock { responder.clock = clock }
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { client.close() }
            return try await use(client)
        }

        static func collected(_ request: Request) async -> HTTP.Server.Answer {
            var content: [Byte] = []
            guard let body = request.content else { return .whole(plain("no body.")) }
            do {
                for try await piece in body { content.append(contentsOf: piece) }
            } catch {
                return .whole(plain("failed \(error)."))
            }
            let trailers = (body.trailers ?? []).map(\.description).joined(separator: ",")
            return .whole(plain("got \(String(decoding: content, as: UTF8.self)) [\(trailers)]."))
        }

        static let length = "POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello"

        static let chunked = "POST /a HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nhe\r\n3;x=y\r\nllo\r\n0\r\nX-Sum: 7\r\n\r\n"

        @Test(.bug("https://github.com/rule-codes/Issues/issues/435"), arguments: [(length, "got hello []."), (chunked, "got hello [X-Sum: 7].")])
        func `a body cut at every byte arrives whole, with its trailers, on one connection`(text: String, expected: String) async throws {
            try await Self.serving(Self.collected) { client in
                let bytes = Array(text.utf8)
                for cut in 1..<bytes.count {
                    client.send(String(decoding: bytes[..<cut], as: UTF8.self))
                    try await Task.sleep(for: .milliseconds(2))
                    client.send(String(decoding: bytes[cut...], as: UTF8.self))
                    let answer = await client.read(until: "].")
                    #expect(answer.hasPrefix("HTTP/1.1 200"))
                    #expect(answer.hasSuffix("\r\n\r\n\(expected)"), "cut at \(cut)")
                }
            }
        }

        @Test
        func `a request without a body has none to read`() async throws {
            try await Self.serving(Self.collected) { client in
                client.send("GET /a HTTP/1.1\r\nHost: localhost\r\n\r\n")
                #expect(await client.read(until: "body.").hasSuffix("no body."))
            }
        }

        @Test
        func `the function reads the first piece before the sender sends the rest`() async throws {
            let first = Async.Gate()
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                var pieces: [String] = []
                do {
                    for try await piece in try #require(request.content) {
                        pieces.append(String(decoding: piece, as: UTF8.self))
                        first.open()
                    }
                } catch {}
                return .whole(plain("\(pieces)."))
            }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 6\r\n\r\none")
                await first.wait()
                client.send("two")
                #expect(await client.read(until: "].").hasSuffix(#"["one", "two"]."#))
            }
        }

        @Test
        func `a body far larger than what the server holds arrives in small pieces`() async throws {
            let size = 32 << 20
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                var (count, largest) = (0, 0)
                do {
                    for try await piece in try #require(request.content) {
                        count += piece.count
                        largest = max(largest, piece.count)
                    }
                } catch {}
                return .whole(plain("\(count) \(largest <= 128 * 1024)."))
            }
            try await Self.serving(limit: size, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\n")
                #expect(await client.push([UInt8](repeating: 0x61, count: size)) == size)
                #expect(await client.read(until: "true.").hasSuffix("\(size) true."))
            }
        }

        @Test(.bug("https://github.com/rule-codes/Issues/issues/435"))
        func `a sender is held back while the function does not read`() async throws {
            let size = 64 << 20
            let release = Async.Gate()
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                var iterator = request.content?.makeAsyncIterator()
                do { _ = try await iterator?.next() } catch {}
                await release.wait()
                return .whole(plain("done."))
            }
            try await Self.serving(limit: size, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\n")
                let sent = await Self.push([UInt8](repeating: 0x61, count: size), from: client, untilStalledFor: .milliseconds(500))
                #expect(sent < size / 2)
                release.open()
                let answer = await client.read(until: "done.")
                #expect(answer.hasSuffix("done."))
                #expect(answer.lowercased().contains("connection: close"))
            }
        }

        @Test
        func `a sender that breaks off fails the body and gets 400`() async throws {
            // SAFETY: the function writes it once and the test reads it after; the lock is held for one step.
            let failure = Mutex<HTTP.Server.Body.Error?>(nil)
            let failed = Async.Gate()
            let events = HTTP.Server.Event.Log()
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                do throws(HTTP.Server.Body.Error) {
                    if let body = request.content { for try await _ in body {} }
                } catch {
                    failure.withLock { $0 = error }
                }
                failed.open()
                return .whole(plain("late."))
            }
            try await Self.serving(events: events, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 9\r\n\r\nhalf")
                _ = shutdown(client.descriptor, Int32(SHUT_WR))
                await failed.wait()
                #expect(failure.withLock { $0 } == .broken)
                let refused = await client.read(until: "\r\n\r\n")
                #expect(refused.hasPrefix("HTTP/1.1 400 "))
                #expect(!refused.contains("late."))
                #expect(await events.holds { if case .answered("POST", "/a", 400, _) = $0 { true } else { false } })
            }
        }

        @Test
        func `a chunk that is malformed fails the body and gets 400`() async throws {
            try await Self.serving(Self.collected) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n")
                #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 400 "))
            }
        }

        @Test(arguments: [
            "Content-Length: 5\r\n\r\nhello",
            "Transfer-Encoding: chunked\r\n\r\n3\r\nhel\r\n2\r\nlo\r\n0\r\n\r\n",
        ])
        func `a body at the limit passes`(body: String) async throws {
            try await Self.serving(limit: 5, Self.collected) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\n\(body)")
                #expect(await client.read(until: "].").hasSuffix("got hello []."))
            }
        }

        @Test(arguments: [
            "Content-Length: 6\r\n\r\nhello!",
            "Transfer-Encoding: chunked\r\n\r\n3\r\nhel\r\n3\r\nlo!\r\n0\r\n\r\n",
        ])
        func `a body past the limit gets 413 whatever the function answers, and the next request is served`(body: String) async throws {
            let events = HTTP.Server.Event.Log()
            try await Self.serving(limit: 5, events: events, Self.collected) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\n\(body)")
                let refused = await client.read(until: "\r\n\r\n")
                #expect(refused.hasPrefix("HTTP/1.1 413"))
                #expect(!refused.contains("failed"))
                #expect(await events.holds { if case .answered("POST", "/a", 413, _) = $0 { true } else { false } })
                client.send(Self.length)
                #expect(await client.read(until: "].").hasSuffix("got hello []."))
            }
        }

        @Test
        func `the function sees the limit it passed`() async throws {
            // SAFETY: the function writes it once and the test reads it after; the lock is held for one step.
            let seen = Mutex<HTTP.Server.Body.Error?>(nil)
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                do throws(HTTP.Server.Body.Error) {
                    if let body = request.content { for try await _ in body {} }
                } catch {
                    seen.withLock { $0 = error }
                }
                return .whole(plain("ok."))
            }
            try await Self.serving(limit: 5, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 6\r\n\r\nhello!")
                _ = await client.read(until: "\r\n\r\n")
                #expect(seen.withLock { $0 } == .tooLong(limit: 5))
            }
        }

        @Test
        func `an answer goes out before the body has ended, and a small rest leaves the connection open`() async throws {
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in .whole(plain("early \(request.target.reference ?? "").")) }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhe")
                let early = await client.read(until: "early /a.")
                #expect(early.hasSuffix("early /a."))
                #expect(!early.lowercased().contains("connection: close"))
                client.send("lloGET /b HTTP/1.1\r\nHost: localhost\r\n\r\n")
                #expect(await client.read(until: "early /b.").hasSuffix("early /b."))
            }
        }

        @Test
        func `an answer before a large rest says close, reaches a client that still sends, and closes`() async throws {
            let size = 32 << 20
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { _ in .whole(plain("early.")) }
            try await Self.serving(limit: size, clock: Moved(), answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\n")
                #expect(await client.push([UInt8](repeating: 0x61, count: 8 << 20)) == 8 << 20)
                let early = await client.read(until: "early.")
                #expect(early.hasSuffix("early."))
                #expect(early.lowercased().contains("connection: close"))
                #expect(await client.ended())
            }
        }

        @Test
        func `a client that sends for longer than the allowed silence after an early answer is not cut off`() async throws {
            let size = 32 << 20
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { _ in .whole(plain("early.")) }
            let clock = Moved()
            try await Self.serving(limit: size, clock: clock, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\n")
                let piece = [UInt8](repeating: 0x61, count: 1024)
                let silence = Duration.seconds(1)
                var elapsed = Duration.zero
                await clock.awaits(silence)
                for _ in 0..<20 {
                    elapsed += .milliseconds(600)
                    await clock.advance(by: .milliseconds(600))
                    #expect(await client.push(piece) == piece.count)
                    await clock.awaits(elapsed + silence)
                }
                #expect(await client.read(until: "early.").hasSuffix("early."))
                await clock.advance(by: silence)
                #expect(await client.ended())
            }
        }

        @Test
        func `an early answer waits for the rest no longer than the deadline`() async throws {
            let size = 32 << 20
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { _ in .whole(plain("early.")) }
            let clock = Moved()
            try await Self.serving(limit: size, deadline: .milliseconds(500), clock: clock, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\n")
                #expect(await client.read(until: "early.").hasSuffix("early."))
                await clock.awaits(.milliseconds(500))
                await clock.advance(by: .milliseconds(500))
                #expect(await client.ended())
            }
        }

        @Test
        func `chunks past the small bound after an answer close the connection`() async throws {
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { _ in .whole(plain("early.")) }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n")
                #expect(await client.read(until: "early.").hasSuffix("early."))
                let size = 80 * 1024
                _ = await client.push(Array("\(String(size, radix: 16))\r\n".utf8) + [UInt8](repeating: 0x61, count: size))
                #expect(await client.ended())
            }
        }

        @Test
        func `100 Continue goes out at the first read and not before`() async throws {
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                arrived.open()
                await release.wait()
                return await Self.collected(request)
            }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-Continue\r\nContent-Length: 5\r\n\r\n")
                await arrived.wait()
                var byte: UInt8 = 0
                #expect(unsafe recv(client.descriptor, &byte, 1, Int32(MSG_DONTWAIT)) == -1)
                release.open()
                #expect(await client.read(until: "\r\n\r\n") == "HTTP/1.1 100 Continue\r\n\r\n")
                client.send("hello")
                let answer = await client.read(until: "].")
                #expect(answer.hasPrefix("HTTP/1.1 200"))
                #expect(answer.hasSuffix("got hello []."))
            }
        }

        @Test
        func `an answer that reads nothing sends no 100 Continue and closes`() async throws {
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { _ in .whole(plain("no.")) }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\n")
                let answer = await client.read(until: "no.")
                #expect(answer.hasPrefix("HTTP/1.1 200"))
                #expect(answer.lowercased().contains("connection: close"))
                #expect(await client.ended())
            }
        }

        @Test
        func `a length past the limit is refused before the client is told to continue`() async throws {
            try await Self.serving(limit: 4, Self.collected) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\n")
                #expect(await client.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 413"))
            }
        }

        @Test
        func `the whole-body form tells a client that waits to continue`() async throws {
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { request in plain("whole \((request.content ?? []).count).") })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: try await events.port()))
            defer { client.close() }
            client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\n")
            #expect(await client.read(until: "\r\n\r\n") == "HTTP/1.1 100 Continue\r\n\r\n")
            client.send("hello")
            #expect(await client.read(until: "whole 5.").hasSuffix("whole 5."))
        }

        @Test
        func `the time limit cuts off a function that waits for a slow sender`() async throws {
            let events = HTTP.Server.Event.Log()
            try await Self.serving(deadline: .milliseconds(200), events: events, Self.collected) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhe")
                let answer = await client.read(until: "\r\n\r\n")
                #expect(answer.hasPrefix("HTTP/1.1 503"))
                #expect(await events.holds { if case .cut("POST", "/a", _, _) = $0 { true } else { false } })
                client.send("llo")
                client.send("GET /b HTTP/1.1\r\nHost: localhost\r\n\r\n")
                #expect(await client.read(until: "body.").hasSuffix("no body."))
            }
        }

        @Test(.bug("https://github.com/rule-codes/Issues/issues/435"))
        func `a streamed answer reads the body while it is written, no faster than the client takes it`() async throws {
            let size = 64 << 20
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                // SAFETY: the stream's one reader calls the closure, one call at a time; the lock is held for one step.
                let source = Mutex(request.content)
                let echo = AsyncStream<[Byte]> {
                    guard let body = source.withLock({ $0 }) else { return nil }
                    var iterator = body.makeAsyncIterator()
                    do { return try await iterator.next() } catch { return nil }
                }
                return .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: echo))
            }
            try await Self.serving(limit: size, answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: \(size)\r\n\r\nfirst ")
                #expect(await client.read(until: "first ").contains("first "))
                #expect(await Self.push([UInt8](repeating: 0x61, count: size), from: client, untilStalledFor: .milliseconds(500)) < size / 2)
            }
        }

        @Test
        func `a small echo ends with its last chunk`() async throws {
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                let echo = AsyncStream<[Byte]> {
                    var iterator = request.content?.makeAsyncIterator()
                    do { return try await iterator?.next() } catch { return nil }
                }
                return .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: echo))
            }
            try await Self.serving(answer) { client in
                client.send(Self.length)
                #expect(await client.read(until: "0\r\n\r\n").hasSuffix("\r\n\r\n5\r\nhello\r\n0\r\n\r\n"))
            }
        }

        @Test
        func `a body read after its answer has gone out is closed`() async throws {
            // SAFETY: the function writes it once and the test reads it after; the lock is held for one step.
            let kept = Mutex<HTTP.Server.Body?>(nil)
            let answer: @Sendable (Request) async -> HTTP.Server.Answer = { request in
                kept.withLock { $0 = request.content }
                return .whole(plain("sent."))
            }
            try await Self.serving(answer) { client in
                client.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhe")
                _ = await client.read(until: "sent.")
                var iterator = try #require(kept.withLock { $0 }).makeAsyncIterator()
                await #expect(throws: HTTP.Server.Body.Error.closed) { try await iterator.next() }
            }
        }

        typealias Piece = Result<[Byte]?, HTTP.Server.Body.Error>

        static func reading(_ body: HTTP.Server.Body?) async -> Piece {
            var iterator = body?.makeAsyncIterator()
            do throws(HTTP.Server.Body.Error) { return .success(try await iterator?.next()) } catch { return .failure(error) }
        }

        @Test(arguments: [
            ("Content-Length: 6\r\n\r\nhello!", HTTP.Server.Body.Error.tooLong(limit: 5)),
            ("Transfer-Encoding: chunked\r\n\r\nzz\r\n", .broken),
        ])
        func `a body that failed fails again in the same way`(body: String, failure: HTTP.Server.Body.Error) async throws {
            let told = Async.Promise<[Piece]>()
            let responder = HTTP.Server.Responder(
                limit: { _ in 5 },
                log: { _ in },
                arriving: { request in
                    told.fulfill([await Self.reading(request.content), await Self.reading(request.content)])
                    return .whole(plain("late."))
                }
            )
            var served = Served(by: responder)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\n\(body)")
            #expect(await told.value() == [.failure(failure), .failure(failure)])
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a second read while the first one waits is refused, and the first gets its piece`() async throws {
            let clock = Moved()
            let refused = Async.Gate()
            let told = Async.Promise<[Piece]>()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    let first = Task { await Self.reading(request.content) }
                    await clock.awaits(20)
                    let second = await Self.reading(request.content)
                    refused.open()
                    told.fulfill([await first.value, second])
                    return .whole(plain("done."))
                }
            )
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\n")
            await refused.wait()
            try await served.send("hello")
            #expect(await told.value() == [.success([Byte](utf8: "hello")), .failure(.closed)])
            #expect(try await served.read(until: "done.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `an answer given while its body is still being read is not sent, and the connection is cut`() async throws {
            let (clock, closes) = (Moved(), Closes())
            let told = Async.Promise<Piece>()
            var responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    Task { told.fulfill(await Self.reading(request.content)) }
                    await clock.awaits(20)
                    return .whole(plain("late."))
                }
            )
            responder.clock = clock
            var served = Served(by: responder, counting: closes)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\n")
            await #expect(throws: Stream.Memory.Failure.cut) { try await served.ended() }
            await served.task.value
            try await served.send("hello")
            #expect(await told.value() == .success([Byte](utf8: "hello")))
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test(arguments: [
            HTTP.Server.Answer.whole(plain("late.")),
            .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: HTTP.Server.Answer.Chunks(AsyncStream { nil }))),
        ])
        func `an answer given while the client is still being told to continue is not sent`(answer: HTTP.Server.Answer) async throws {
            let release = Async.Gate()
            let told = Async.Promise<Piece>()
            let responder = HTTP.Server.Responder(
                log: { _ in },
                arriving: { request in
                    Task { told.fulfill(await Self.reading(request.content)) }
                    await release.wait()
                    return answer
                }
            )
            var served = Served(by: responder, capacity: 1)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\n")
            let start = try await served.read(until: "H")
            release.open()
            await served.task.value
            let rest = try await served.read(until: "\r\n\r\n")
            #expect(start + rest == "HTTP/1.1 100 Continue\r\n\r\n")
            try await served.send("h")
            #expect(await told.value() == .success([Byte](utf8: "h")))
            await #expect(throws: Stream.Memory.Failure.cut) { try await served.ended() }
        }

        @Test
        func `a connection cut in the middle of a body breaks it and gets no answer`() async throws {
            let (events, closes) = (HTTP.Server.Event.Log(), Closes())
            let told = Async.Promise<[Piece]>()
            let responder = HTTP.Server.Responder(
                log: events.log,
                arriving: { request in
                    told.fulfill([await Self.reading(request.content), await Self.reading(request.content)])
                    return .whole(plain("late."))
                }
            )
            var served = Served(by: responder, counting: closes)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhe")
            await served.client.writer.close()
            #expect(await told.value() == [.success([Byte](utf8: "he")), .failure(.broken)])
            await served.task.value
            #expect(events.all.isEmpty)
            #expect(closes.readers == 1)
            #expect(closes.writers == 1)
        }

        @Test
        func `a client that is told to continue and no longer reads breaks its body, and the connection ends`() async throws {
            let (arrived, release) = (Async.Gate(), Async.Gate())
            let events = HTTP.Server.Event.Log()
            let told = Async.Promise<[Piece]>()
            var responder = HTTP.Server.Responder(
                log: events.log,
                arriving: { request in
                    arrived.open()
                    await release.wait()
                    told.fulfill([await Self.reading(request.content), await Self.reading(request.content)])
                    return .whole(plain("late."))
                }
            )
            responder.clock = Moved()
            var served = Served(by: responder)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nExpect: 100-continue\r\nContent-Length: 5\r\n\r\n")
            await arrived.wait()
            await served.client.reader.close()
            release.open()
            #expect(await told.value() == [.failure(.broken), .failure(.broken)])
            await served.task.value
            #expect(events.all.isEmpty)
        }

        @Test
        func `the rest of a body nobody read has the time that its bytes earn`() async throws {
            let clock = Moved()
            var responder = HTTP.Server.Responder(log: { _ in }, arriving: { request in .whole(plain("at \(request.target.reference ?? "").")) })
            responder.deadline = .seconds(3_600)
            responder.clock = clock
            var served = Served(by: responder)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nContent-Length: 40000\r\n\r\n")
            #expect(try await served.read(until: "at /a.").hasPrefix("HTTP/1.1 200"))
            await clock.awaits(20)
            await clock.advance(10)
            try await served.send(String(repeating: "a", count: 15_000))
            await clock.awaits(30)
            await clock.advance(15)
            try await served.send(String(repeating: "a", count: 25_000) + "GET /b HTTP/1.1\r\nHost: localhost\r\n\r\n")
            #expect(try await served.read(until: "at /b.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }

        @Test
        func `a rest of exactly the small bound after an answer leaves the connection open`() async throws {
            var responder = HTTP.Server.Responder(log: { _ in }, arriving: { request in .whole(plain("at \(request.target.reference ?? "").")) })
            responder.clock = Moved()
            var served = Served(by: responder)
            try await served.send("POST /a HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n")
            #expect(try await served.read(until: "at /a.").hasPrefix("HTTP/1.1 200"))
            let rest = String(repeating: "a", count: 65_536)
            try await served.send("10000\r\n" + rest + "\r\n0\r\n\r\nGET /b HTTP/1.1\r\nHost: localhost\r\n\r\n")
            #expect(try await served.read(until: "at /b.").hasPrefix("HTTP/1.1 200"))
            await served.client.close()
            await served.task.value
        }
    }
#endif
