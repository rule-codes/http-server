#if Socket && !os(Windows)
    import Clock_Concurrency
    public import HTTP
    public import HTTP_Server
    import IETF_RFC_9113
    import Ownership
    public import Socket
    public import Stream

    extension HTTP.Server.Responder {
        public func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            multiplexing connection: consuming Stream.Duplex<Reader, Writer>,
            peer: Socket.Address? = nil,
            local: Socket.Address? = nil,
            below: some Sendable = ()
        ) async where Reader.End == Void, Writer.End == Void {
            await converse(multiplexing: connection, Facts(peer: peer, local: local, version: IETF.RFC.`9113`.Version.value, below: below))
        }

        public func converse(multiplexing connection: consuming Socket.Connection, below: some Sendable = ()) async {
            let facts = Below(connection, below).facts(IETF.RFC.`9113`.Version.value)
            await converse(multiplexing: connection, facts)
        }

        private func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            multiplexing connection: consuming Stream.Duplex<Reader, Writer>,
            _ facts: Facts
        ) async where Reader.End == Void, Writer.End == Void {
            let connection = Ownership.Latch(connection)
            await converse { exchanges in
                exchanges.start { [self] id in
                    if let connection = connection.take() { await multiplex(connection, facts, until: exchanges.switched(id)) }
                }
            }
        }

        func multiplex<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ connection: consuming Stream.Duplex<Reader, Writer>,
            _ facts: Facts,
            until stop: AsyncStream<Never>
        ) async where Reader.End == Void, Writer.End == Void {
            let multiplex: Multiplex
            do throws(IETF.RFC.`9113`.Connection.Error) {
                multiplex = try Multiplex(for: self, facts, elapsed: Self.elapsed(on: clock))
            } catch {
                log(.refused(method: "", path: ""))
                return await connection.close()
            }
            let reader = Ownership.Latch(connection.reader)
            let writer = Ownership.Latch(connection.writer)
            let rest = Ownership.Latch<Stream.Prefixed<Reader>>()
            await withTaskCancellationHandler {
                async let _: Void = Self.drain(multiplex, after: stop)
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { [self] in await read(reader, into: multiplex, leaving: rest) }
                    if let writer = writer.take() { await multiplex.write(to: writer) }
                    group.cancelAll()
                }
                if let rest = rest.take() { await linger(rest) }
                await multiplex.ended()
            } onCancel: {
                multiplex.cut()
            }
        }

        private func read<Reader: Stream.Reader & ~Copyable & Sendable>(
            _ reader: Ownership.Latch<Reader>,
            into multiplex: Multiplex,
            leaving rest: Ownership.Latch<Stream.Prefixed<Reader>>
        ) async where Reader.End == Void {
            if let reader = reader.take(), let left = await multiplex.read(from: reader, on: clock) { _ = rest.store(left) }
        }

        private static func drain(_ multiplex: Multiplex, after stop: AsyncStream<Never>) async {
            await stop.ended()
            if !Task.isCancelled { multiplex.drain() }
        }

        private static func elapsed<Clocked: Clock.`Protocol`>(on clock: Clocked) -> @Sendable () -> Duration where Clocked.Duration == Duration {
            let start = clock.now
            return { clock.spent(since: start) }
        }
    }
#endif
