#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112

    extension HTTP.Server.Responder {
        enum Arriving {
            case head(IETF.RFC.`9112`.Request.Head)
            case multiplexed
            case refused(IETF.RFC.`9110`.Status)
            case gone
        }
    }
#endif
