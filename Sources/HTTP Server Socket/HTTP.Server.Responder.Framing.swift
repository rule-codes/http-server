#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder {
        struct Framing: Sendable {
            let head: [Byte]
            let status: Int
            let coded: Bool
            let stated: Int?
            let ending: Bool
            let trailers: IETF.RFC.`9110`.Message.Trailers
        }
    }
#endif
