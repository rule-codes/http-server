#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder {
        struct Streaming: Sendable {
            let method: IETF.RFC.`9110`.Method
            let target: IETF.RFC.`9110`.Target
            let started: ContinuousClock.Instant
        }
    }
#endif
