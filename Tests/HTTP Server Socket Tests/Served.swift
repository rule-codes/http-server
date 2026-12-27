#if Socket && !os(Windows)
    import Async_Shutdown
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import Ownership
    import Socket
    import Stream
    import Stream_Test_Support

    struct Served: ~Copyable {
        var client: Stream.Memory.Duplex

        let task: Task<Void, Never>

        let shutdown: Async.Shutdown
    }

    extension Served {
        init(
            by responder: HTTP.Server.Responder,
            peer: Socket.Address? = nil,
            local: Socket.Address? = nil,
            below: some Sendable = (),
            capacity: Cardinal = 65_536,
            counting closes: Closes = Closes()
        ) {
            self.init(capacity: capacity) { await responder.converse(over: closes.counting($0), peer: peer, local: local, below: below) }
        }

        init(capacity: Cardinal, _ converse: @escaping @Sendable (consuming Stream.Memory.Duplex) async -> Void) {
            let ends = Stream.Memory.pair(capacity: capacity)
            let server = Ownership.Latch(ends.second)
            let shutdown = Async.Shutdown()
            self.client = ends.first
            self.shutdown = shutdown
            self.task = Task {
                await shutdown.scope {
                    guard let server = server.take() else { return }
                    await converse(server)
                }
            }
        }

        mutating func send(_ text: String) async throws {
            let bytes = [Byte](utf8: text)
            try await client.writer.write(bytes.span)
        }

        mutating func read(until marker: String) async throws -> String {
            var received = ""
            while !received.contains(marker) {
                let next = try await Stream.Laws.read(once: &client.reader, maximum: 4_096)
                received += String(decoding: next.bytes.map(\.bitPattern), as: UTF8.self)
                if next.ended { break }
            }
            return received
        }

        mutating func ended() async throws(Stream.Memory.Failure) -> Bool {
            try await Stream.Laws.read(once: &client.reader, maximum: 4_096).ended
        }
    }
#endif
