#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        enum Writing: Sendable {
            case bytes([Byte])
            case ended
            case wait(AsyncStream<Never>)
        }
    }
#endif
