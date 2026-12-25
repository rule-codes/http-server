#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder.Arrival where Reader: ~Copyable, Writer: ~Copyable {
        enum Progress {
            case arriving
            case ended(IETF.RFC.`9110`.Message.Trailers)
            case broken(IETF.RFC.`9110`.Status?)
        }
    }
#endif
