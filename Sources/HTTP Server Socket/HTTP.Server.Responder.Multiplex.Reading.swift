#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        enum Reading: Sendable {
            case bytes([Byte])
            case ended
            case failed(HTTP.Server.Body.Error)
            case wait(AsyncStream<Never>, within: Duration)
        }
    }
#endif
