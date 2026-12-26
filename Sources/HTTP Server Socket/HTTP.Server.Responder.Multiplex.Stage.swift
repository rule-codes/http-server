#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        enum Stage {
            case running
            case ending
            case over
        }
    }
#endif
