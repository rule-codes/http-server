#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9112

    extension HTTP.Server.Responder.Decoder {
        enum Event {
            case begun
            case multiplexed
            case request(IETF.RFC.`9112`.Connection.Server.Decoder.Event)
        }
    }
#endif
