#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        enum Signal {
            case cancelled(Task<Void, Never>)
            case ended(AsyncStream<Never>.Continuation)
            case gone(AsyncStream<Void>.Continuation)
            case sent(AsyncStream<Void>.Continuation)
        }
    }

    extension HTTP.Server.Responder.Multiplex.Signal {
        func send() {
            switch self {
            case .cancelled(let task): task.cancel()
            case .ended(let waiter): waiter.finish()
            case .gone(let sender): sender.finish()

            case .sent(let sender):
                sender.yield()
                sender.finish()
            }
        }
    }
#endif
