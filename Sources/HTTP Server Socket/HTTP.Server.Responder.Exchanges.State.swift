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
            var streaming = true
            var expired = false
            var timers: [Task<Void, Never>] = []
            var freed: AsyncStream<Never>.Continuation?
        }
    }

    extension HTTP.Server.Responder.Exchanges.State {
        func tasks(in phase: HTTP.Server.Responder.Exchanges.Phase) -> [Task<Void, Never>] {
            phases.compactMap { $0.value == phase ? tasks[$0.key] : nil }
        }
    }
#endif
