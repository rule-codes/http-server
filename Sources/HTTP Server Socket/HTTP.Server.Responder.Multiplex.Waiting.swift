#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        enum Waiting: Sendable {
            case within(Duration)
            case wait(AsyncStream<Never>)
        }
    }
#endif
