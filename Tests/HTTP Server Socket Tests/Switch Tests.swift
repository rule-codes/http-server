#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Standard_Library_Extensions_Test_Support
    import Testing

    typealias Reply = HTTP.Server.Responder.Reply
    typealias Switch = HTTP.Server.Responder.Switch

    let upgrade = "GET /echo HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\n"

    func refused(_ refusal: Switch.Refusal) -> Reply {
        .answer(.whole(plain("refused \(refusal)")))
    }

    @Sendable func switching<Content>(_ request: IETF.RFC.`9110`.Message.Request<Content>) async -> Reply {
        do throws(Switch.Refusal) {
            if request.method == .connect { return .switching(try Switch(tunnelling: request, run: echo)) }
            return .switching(try Switch(upgrading: request, to: "echo", run: echo))
        } catch {
            return refused(error)
        }
    }

    func started(_ responder: HTTP.Server.Responder, _ events: HTTP.Server.Event.Log) async throws -> (server: Task<Void, any Swift.Error>, port: Int) {
        let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
        return (server, try await events.port())
    }

    @Suite(.hang) struct `Switch Tests` {
        @Test
        func `an upgrade the client asked for gets 101 and the connection, which echoes`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send(upgrade)
            let head = await socket.read(until: "\r\n\r\n")
            #expect(head.hasPrefix("HTTP/1.1 101"))
            #expect(head.lowercased().contains("upgrade: echo\r\n"))
            #expect(head.lowercased().contains("connection: upgrade\r\n"))
            #expect(!head.lowercased().contains("content-length"))
            socket.send("GET /after HTTP/1.1\r\n\r\n")
            #expect(await socket.read(until: "\r\n\r\n") == "GET /after HTTP/1.1\r\n\r\n")
            socket.close()
            #expect(await events.holds { if case .answered("GET", "/echo", 101, _) = $0 { true } else { false } })
        }

        @Test
        func `a CONNECT gets 200 without a length and then a tunnel`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n")
            let head = await socket.read(until: "\r\n\r\n")
            #expect(head.hasPrefix("HTTP/1.1 200"))
            #expect(!head.lowercased().contains("content-length"))
            #expect(!head.lowercased().contains("transfer-encoding"))
            #expect(!head.lowercased().contains("connection:"))
            socket.send("through")
            #expect(await socket.read(until: "through") == "through")
            socket.close()
        }

        @Test
        func `bytes that came with the request are the first the function reads`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send(upgrade + "early bytes")
            let answer = await socket.read(until: "early bytes")
            #expect(answer.hasPrefix("HTTP/1.1 101"))
            #expect(answer.hasSuffix("\r\n\r\nearly bytes"))
            socket.close()
        }

        @Test
        func `a content the function did not read is taken before the switch and is not handed over`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, arrivingSwitching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("POST /echo HTTP/1.1\r\nHost: localhost\r\nConnection: upgrade\r\nUpgrade: echo\r\nExpect: 100-continue\r\nContent-Length: 7\r\n\r\n")
            let invited = await socket.read(until: "\r\n\r\n")
            #expect(invited.hasPrefix("HTTP/1.1 100"))
            socket.send("contentafter")
            let answer = await socket.read(until: "after")
            #expect(answer.hasPrefix("HTTP/1.1 101"))
            #expect(answer.hasSuffix("\r\n\r\nafter"))
            socket.close()
        }

        @Test
        func `a request whose content is over the limit is refused with 413 and is not switched`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 4 }, log: events.log, switching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("POST /echo HTTP/1.1\r\nHost: localhost\r\nConnection: upgrade\r\nUpgrade: echo\r\nContent-Length: 9\r\n\r\ntoo large")
            let answer = await socket.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 413"))
            socket.close()
        }

        @Test
        func `a switch that was not asked for is refused by a typed error`() async throws {
            let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: .origin(path: try .init("/"), query: nil), headers: [])
            do throws(Switch.Refusal) {
                _ = try Switch(upgrading: request, to: "echo", run: echo)
                Issue.record("switched without an Upgrade field")
            } catch {
                #expect(error == .notOffered(protocol: "echo"))
            }
            do throws(Switch.Refusal) {
                _ = try Switch(tunnelling: request, run: echo)
                Issue.record("tunnelled a GET")
            } catch {
                #expect(error == .notConnect(method: .get))
            }
        }

        @Test
        func `an HTTP/1.0 request is not upgraded`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: switching), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("GET /echo HTTP/1.0\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\n")
            let answer = await socket.read(until: "refused")
            #expect(answer.contains(" 200"))
            #expect(!answer.contains(" 101"))
            socket.close()
        }

        @Test
        func `a switch made from another request is answered with 500 and never runs`() async throws {
            let events = HTTP.Server.Event.Log()
            let ran = Async.Gate()
            let other = IETF.RFC.`9110`.Message.Request<[Byte]>(
                method: .connect,
                target: .asterisk,
                headers: []
            )
            let made = try Switch(tunnelling: other) { (_: consuming Switch.Connection, _: Switch.Stop) async in ran.open() }
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: { _ in .switching(made) }), events)
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("GET /plain HTTP/1.1\r\nHost: localhost\r\n\r\n")
            let answer = await socket.read(until: "\r\n\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 500"))
            #expect(!ran.isOpen)
            #expect(await events.holds { if case .answered("GET", "/plain", 500, _) = $0 { true } else { false } })
            socket.close()
        }

        @Test
        func `the connection ends when the function returns at once`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(
                .init(
                    limit: { _ in 64 },
                    log: events.log,
                    switching: { request in
                        do throws(Switch.Refusal) {
                            return .switching(try Switch(upgrading: request, to: "echo") { (_: consuming Switch.Connection, _: Switch.Stop) async in })
                        } catch {
                            return refused(error)
                        }
                    }
                ),
                events
            )
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send(upgrade)
            #expect(await socket.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 101"))
            #expect(await socket.ended())
            socket.close()
        }

        @Test
        func `the connection ends and is logged as cut off when the function throws`() async throws {
            struct Broken: Swift.Error {}
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(
                .init(
                    limit: { _ in 64 },
                    log: events.log,
                    switching: { request in
                        do throws(Switch.Refusal) {
                            return .switching(
                                try Switch(upgrading: request, to: "echo") { (_: consuming Switch.Connection, _: Switch.Stop) async throws(Broken) in throw Broken() }
                            )
                        } catch {
                            return refused(error)
                        }
                    }
                ),
                events
            )
            defer { server.cancel() }
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send(upgrade)
            #expect(await socket.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 101"))
            #expect(await socket.ended())
            #expect(await events.holds { if case .cut("GET", "/echo", _, _) = $0 { true } else { false } })
            socket.close()
        }

        @Test
        func `other connections go on while one is switched, and a stop lets the switched ones say goodbye`() async throws {
            let events = HTTP.Server.Event.Log()
            let (server, port) = try await started(.init(limit: { _ in 64 }, log: events.log, switching: switching), events)
            let first = try #require(HTTP.Server.Client(port: port))
            first.send(upgrade)
            #expect(await first.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 101"))
            let second = try #require(HTTP.Server.Client(port: port))
            second.send(upgrade)
            #expect(await second.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 101"))
            let third = try #require(HTTP.Server.Client(port: port))
            third.send("GET /other HTTP/1.1\r\nHost: localhost\r\n\r\n")
            #expect(await third.read(until: "refused").hasPrefix("HTTP/1.1 200"))
            first.send("one")
            #expect(await first.read(until: "one") == "one")
            server.cancel()
            #expect(await first.read(until: "goodbye") == "goodbye")
            #expect(await second.read(until: "goodbye") == "goodbye")
            try await server.value
            #expect(events.all.last == .stopped)
            first.close()
            second.close()
            third.close()
        }

        @Test
        func `a function that does not end after it is told to stop is cancelled after the deadline`() async throws {
            let events = HTTP.Server.Event.Log()
            let cancelled = Async.Gate()
            let clock = Moved()
            var responder = HTTP.Server.Responder(
                limit: { _ in 64 },
                deadline: .milliseconds(200),
                log: events.log,
                switching: { request in
                    do throws(Switch.Refusal) {
                        return .switching(
                            try Switch(upgrading: request, to: "echo") { (_: consuming Switch.Connection, _: Switch.Stop) async in
                                for await _ in AsyncStream<Never>.makeStream().stream {}
                                cancelled.open()
                            }
                        )
                    } catch {
                        return refused(error)
                    }
                }
            )
            responder.clock = clock
            let (server, port) = try await started(responder, events)
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send(upgrade)
            #expect(await socket.read(until: "\r\n\r\n").hasPrefix("HTTP/1.1 101"))
            await clock.advance(1)
            #expect(!cancelled.isOpen)
            server.cancel()
            await clock.awaits(.milliseconds(1_200))
            await clock.advance(by: .milliseconds(200))
            try await server.value
            #expect(cancelled.isOpen)
            socket.close()
        }
    }
#endif
