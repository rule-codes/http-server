#if Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import IETF_RFC_9110
    import IO
    import Socket
    import Socket_Event
    import Testing

    @Suite struct `HTTP.Server.Responder.Below Tests` {
        static func namingNothing() throws(Socket.Failure) -> IO<Socket.Capabilities> {
            let platform = try IO<Socket.Capabilities>.platform()
            let whole = platform.capabilities
            return IO(
                capabilities: Socket.Capabilities(
                    open: whole.open,
                    connect: whole.connect,
                    accept: whole.accept,
                    read: whole.read,
                    write: whole.write,
                    receive: whole.receive,
                    send: whole.send,
                    address: { _ throws(Socket.Failure) in throw .right(.invalidDescriptor) },
                    peer: { _ throws(Socket.Failure) in throw .right(.invalidDescriptor) },
                    end: whole.end,
                    reset: whole.reset,
                    close: whole.close
                ),
                runner: platform.runner
            )
        }

        @Test
        func `a connection whose addresses cannot be read is served without them`() async throws {
            let listener = try await Socket.Listener(on: .ipv4(.loopback(port: 0)), io: .platform())
            let port = try #require(`HTTP.Server.Responder Tests`.port(try listener.address))
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            let accepted = try await listener.accept(io: Self.namingNothing())
            let facts = HTTP.Server.Responder.Below(accepted.connection, ()).facts(try IETF.RFC.`9110`.Version(major: 1, minor: 1))
            #expect(facts.peer == nil)
            #expect(facts.local == nil)
            await accepted.connection.close()
            await listener.close()
        }
    }
#endif
