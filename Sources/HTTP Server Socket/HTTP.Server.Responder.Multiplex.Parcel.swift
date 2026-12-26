#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_7541

    extension HTTP.Server.Responder.Multiplex {
        struct Parcel: Sendable {
            let head: [IETF.RFC.`7541`.Field]
            let content: [Byte]
            let trailers: [IETF.RFC.`7541`.Field]
        }
    }
#endif
