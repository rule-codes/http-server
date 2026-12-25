#if Socket && !os(Windows)
    public import Byte
    package import Clock_Concurrency
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9110
    import ISO_9945_Kernel_Terminal
    import Terminal

    extension HTTP.Server {
        public struct Responder: Sendable {
            public let limit: @Sendable (IETF.RFC.`9110`.MediaType?) -> Int

            public let deadline: Duration

            public var limits = Limits()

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
                self.form = .whole(answer)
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
                self.form = .arriving(answer)
            }

            public init(
                limit: @escaping @Sendable (IETF.RFC.`9110`.MediaType?) -> Int = { _ in HTTP.Server.Responder.body },
                deadline: Duration = HTTP.Server.Responder.deadline,
                log: @escaping @Sendable (Event) -> Void = HTTP.Server.Responder.stderr,
                answer: @escaping @Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
            ) {
                self.init(limit: limit, deadline: deadline, log: log) { request in .whole(await answer(request)) }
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
                self.form = .wholeSwitching(answer)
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
#endif
