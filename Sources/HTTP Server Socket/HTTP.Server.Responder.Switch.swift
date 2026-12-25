#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9110
    public import Socket
    public import Stream

    extension HTTP.Server.Responder {
        public struct Switch: Sendable {
            let kind: Kind

            let headers: IETF.RFC.`9110`.Message.Headers

            let run: Run

            private init<Content>(
                _ kind: Kind,
                asked request: IETF.RFC.`9110`.Message.Request<Content>,
                headers: IETF.RFC.`9110`.Message.Headers,
                run: Run
            ) throws(Refusal) {
                if let refusal = kind.refusal(method: request.method, headers: request.headers) { throw refusal }
                self.kind = kind
                self.headers = headers
                self.run = run
            }
        }
    }

    extension HTTP.Server.Responder.Switch {
        public typealias Connection = Stream.Duplex<Stream.Prefixed<Socket.Reader>, Socket.Writer>

        public typealias Stop = AsyncStream<Never>

        public init<Content, Failure: Swift.Error>(
            upgrading request: IETF.RFC.`9110`.Message.Request<Content>,
            to name: String,
            headers: IETF.RFC.`9110`.Message.Headers = [],
            run: @escaping @Sendable (consuming Connection, Stop) async throws(Failure) -> Void
        ) throws(Refusal) {
            try self.init(.upgrade(name), asked: request, headers: headers, run: Self.run(run))
        }

        public init<Content, Failure: Swift.Error>(
            tunnelling request: IETF.RFC.`9110`.Message.Request<Content>,
            headers: IETF.RFC.`9110`.Message.Headers = [],
            run: @escaping @Sendable (consuming Connection, Stop) async throws(Failure) -> Void
        ) throws(Refusal) {
            try self.init(.tunnel, asked: request, headers: headers, run: Self.run(run))
        }

        public init<Content>(
            upgrading request: IETF.RFC.`9110`.Message.Request<Content>,
            to name: String,
            headers: IETF.RFC.`9110`.Message.Headers = [],
            conversation: some Conversation
        ) throws(Refusal) {
            try self.init(.upgrade(name), asked: request, headers: headers, run: .any(conversation))
        }

        public init<Content>(
            tunnelling request: IETF.RFC.`9110`.Message.Request<Content>,
            headers: IETF.RFC.`9110`.Message.Headers = [],
            conversation: some Conversation
        ) throws(Refusal) {
            try self.init(.tunnel, asked: request, headers: headers, run: .any(conversation))
        }

        private static func run<Failure: Swift.Error>(
            _ run: @escaping @Sendable (consuming Connection, Stop) async throws(Failure) -> Void
        ) -> Run {
            .socket { connection, stop in
                do throws(Failure) {
                    try await run(connection, stop)
                } catch {
                    return false
                }
                return true
            }
        }
    }
#endif
