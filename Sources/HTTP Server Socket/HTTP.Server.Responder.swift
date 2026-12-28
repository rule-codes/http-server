#if Socket && !os(Windows)
    import Async_Shutdown
    public import Byte
    package import Clock_Concurrency
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9110
    import ISO_9945_Kernel_Terminal
    import Ownership
    public import Socket
    public import Stream
    import Terminal

    extension HTTP.Server {
        public struct Responder: Sendable {
            public let limit: @Sendable (IETF.RFC.`9110`.MediaType?) -> Int

            public var deadline: Duration?

            public var limits = Limits()

            public var multiplexing = Multiplexing()

            package var clock: any Clock.`Protocol`<Duration> = ContinuousClock()

            let form: Form

            public let log: @Sendable (Event) -> Void

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> Answer
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .whole { request, _ in await answer(request) }
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                arriving answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<Body>) async -> Answer
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .arriving { request, _ in await answer(request) }
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .whole { request, _ in .whole(await answer(request)) }
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                switching answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> Reply
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .wholeSwitching { request, _ in await answer(request) }
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                arrivingSwitching answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>) async -> Reply
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .arrivingSwitching { request, _ in await answer(request) }
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>, Facts) async -> Answer
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .whole(answer)
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                arriving answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<Body>, Facts) async -> Answer
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .arriving(answer)
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                switching answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>, Facts) async -> Reply
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .wholeSwitching(answer)
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                arrivingSwitching answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<Body>, Facts) async -> Reply
            ) {
                self.limit = limit
                self.deadline = deadline
                self.log = log
                self.form = .arrivingSwitching(answer)
            }
        }
    }

    extension HTTP.Server.Responder {
        public static let deadline: Duration = .seconds(30)

        public static let body = 1024 * 1024

        public static let stderr: @Sendable (HTTP.Server.Event) -> Void = { event in
            do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                try Terminal.Stream.stderr.write([Byte](utf8: "\(event)\n"))
            } catch {}
        }
    }

    extension HTTP.Server.Responder {
        public func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            over connection: consuming Stream.Duplex<Reader, Writer>,
            peer: Socket.Address? = nil,
            local: Socket.Address? = nil,
            below: some Sendable = ()
        ) async where Reader.End == Void, Writer.End == Void {
            await converse(over: connection, Below(peer: peer, local: local, below))
        }

        public func converse(over connection: consuming Socket.Connection, below: some Sendable = ()) async {
            let beneath = Below(connection, below)
            await converse(over: connection, beneath)
        }

        private func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            over connection: consuming Stream.Duplex<Reader, Writer>,
            _ below: Below<Reader, Writer>
        ) async where Reader.End == Void, Writer.End == Void {
            let connection = Ownership.Latch(connection)
            await converse { exchanges in
                if let connection = connection.take() { start(connection, below, in: exchanges) }
            }
        }

        func converse(_ start: (Exchanges) -> Void) async {
            let exchanges = Exchanges(on: clock)
            await Async.Shutdown.handling {
                start(exchanges)
                await withTaskCancellationHandler {
                    await exchanges.ended()
                } onCancel: {
                    exchanges.expire()
                }
            } onRequest: {
                exchanges.drain(within: nil)
            }
        }

        func start<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ connection: consuming Stream.Duplex<Reader, Writer>,
            _ below: Below<Reader, Writer>,
            in exchanges: Exchanges
        ) where Reader.End == Void, Writer.End == Void {
            let connection = Ownership.Latch(connection)
            exchanges.start { [self] id in
                guard let connection = connection.take() else { return }
                await converse(connection, below, id, exchanges)
            }
        }
    }
#endif
