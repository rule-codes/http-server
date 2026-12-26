#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_7541
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex {
        enum Piece: Sendable {
            case fields([IETF.RFC.`7541`.Field], IETF.RFC.`9113`.Stream.End)
            case content(ArraySlice<Byte>, IETF.RFC.`9113`.Stream.End)
        }
    }
#endif
