#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import Socket

    extension HTTP.Server.Responder.Arrival {
        struct State: ~Copyable {
            var messages: HTTP.Server.Responder.Messages?
            var writer: Socket.Writer?
            var progress = Progress.arriving
            var count = 0
            var over = false
            var expects: Bool
            var sealed = false
            var end: AsyncStream<Never>.Continuation?
        }
    }
#endif
