#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder {
        enum Part: Sendable {
            case chunk([Byte])
            case end
            case failed
        }
    }
#endif
