#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder.Exchanges {
        enum Phase {
            case idle
            case busy
            case streaming
            case switched
        }
    }
#endif
