#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder {
        enum Form: Sendable {
            case whole(@Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>, Facts) async -> HTTP.Server.Answer)
            case arriving(@Sendable (IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>, Facts) async -> HTTP.Server.Answer)
            case wholeSwitching(@Sendable (IETF.RFC.`9110`.Message.Request<[Byte]>, Facts) async -> Reply)
            case arrivingSwitching(@Sendable (IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>, Facts) async -> Reply)
        }
    }
#endif
