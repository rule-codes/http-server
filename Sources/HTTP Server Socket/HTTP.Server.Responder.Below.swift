#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        struct Below<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>: Sendable
        where Reader.End == Void, Writer.End == Void {
            let facts: @Sendable (IETF.RFC.`9110`.Version) -> Facts

            let run: @Sendable (Switch.Run) -> Run?
        }
    }

    extension HTTP.Server.Responder.Below where Reader: ~Copyable, Writer: ~Copyable {
        typealias Run = @Sendable (consuming Stream.Duplex<Stream.Prefixed<Reader>, Writer>, HTTP.Server.Responder.Switch.Stop) async -> Bool

        init(peer: Socket.Address?, local: Socket.Address?, _ value: some Sendable) {
            self.facts = { HTTP.Server.Responder.Facts(peer: peer, local: local, version: $0, below: value) }
            self.run = { run in
                guard case .any(let conversation) = run else { return nil }
                return { connection, stop in await conversation.isConversed(over: connection, until: stop) }
            }
        }
    }

    extension HTTP.Server.Responder.Below where Reader == Socket.Reader, Writer == Socket.Writer {
        init(_ connection: borrowing Socket.Connection, peer: Socket.Address?, _ value: some Sendable = ()) {
            let local = Self.known { () throws(Socket.Failure) in try connection.address }
            self.facts = { HTTP.Server.Responder.Facts(peer: peer, local: local, version: $0, below: value) }
            self.run = { run in
                switch run {
                case .socket(let run): run
                case .any(let conversation): { connection, stop in await conversation.isConversed(over: connection, until: stop) }
                }
            }
        }

        init(_ connection: borrowing Socket.Connection, _ value: some Sendable) {
            self.init(connection, peer: Self.known { () throws(Socket.Failure) in try connection.peer }, value)
        }

        private static func known(_ address: () throws(Socket.Failure) -> Socket.Address?) -> Socket.Address? {
            var known: Socket.Address?
            do throws(Socket.Failure) { known = try address() } catch {}
            return known
        }
    }
#endif
