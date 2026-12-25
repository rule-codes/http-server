#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder {
        enum Outcome {
            case whole
            case cut
            case gone
            case expired
        }
    }
#endif
