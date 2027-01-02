#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Async_Promise
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Kernel
    import Socket
    import Socket_Event
    import Stream_Test_Support
    import Testing

    @Suite struct `HTTP.Server.Responder.address Tests` {
        static let responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })

        static func port(at address: Socket.Address) async throws -> IETF.RFC.`3986`.URI.Port {
            let listener = try await Socket.Listener(on: .ipv4(.loopback(port: 0)), io: .platform())
            return HTTP.Server.Responder.Listener(listener, at: address, of: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), for: responder).port
        }

        @Test(arguments: ["127.0.0.1", "[::1]"])
        func `an IP address of either kind is listened on at the port asked for`(host: String) async throws {
            let address = try #require(HTTP.Server.Responder.address(host: try IETF.RFC.`3986`.URI.Host(host), port: 8_080))
            switch address {
            case .ipv4: #expect(host == "127.0.0.1")
            case .ipv6: #expect(host == "[::1]")
            case .unix: Issue.record("an IP address became a path")
            }
            #expect(try await Self.port(at: address) == 8_080)
        }

        @Test
        func `a path has no port`() async throws {
            #expect(try await Self.port(at: .unix(try Kernel.Socket.Address.Unix(path: "/tmp/never-opened"))) == 0)
        }

        @Test
        func `work beside a server is cancelled and awaited when the server is told to stop`() async throws {
            let events = HTTP.Server.Event.Log()
            let ended = Async.Gate()
            let responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("here") })
            let host = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
            let server = Task {
                try await responder.serve(
                    host: host,
                    port: 0,
                    beside: [
                        {
                            for await _ in AsyncStream<Never>.makeStream().stream {}
                            ended.open()
                        }
                    ]
                )
            }
            _ = try await events.port()
            #expect(!ended.isOpen)
            server.cancel()
            try await server.value
            #expect(ended.isOpen)
        }

        @Test
        func `a socket whose client has gone has no address of its peer`() async {
            await #expect(processExitsWith: .success) {
                let listener = try await Socket.Listener(on: .ipv4(.loopback(port: 0)), io: .platform())
                let port = try #require(`HTTP.Server.Responder Tests`.port(try listener.address))
                let client = try #require(HTTP.Server.Client(port: port))
                let accepted = try await listener.accept()
                client.reset()
                let below = HTTP.Server.Responder.Below(accepted.connection, ())
                let facts = below.facts(try IETF.RFC.`9110`.Version(major: 1, minor: 1))
                #expect(facts.peer == nil)
                #expect(`HTTP.Server.Responder Tests`.port(facts.local) == port)
                await listener.close()
            }
        }
    }
#endif
