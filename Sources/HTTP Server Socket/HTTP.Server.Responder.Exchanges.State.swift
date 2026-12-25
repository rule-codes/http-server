#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder.Exchanges {

        struct State: ~Copyable {
            var stopping = false
            var next = 0
            var phases: [Int: Phase] = [:]
            var tasks: [Int: Task<Void, Never>] = [:]
            var stops: [Int: AsyncStream<Never>.Continuation] = [:]
            var expired = false
            var freed: AsyncStream<Void>.Continuation?
        }
    }
#endif
