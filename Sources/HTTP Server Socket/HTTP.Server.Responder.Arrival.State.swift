#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import Stream

    extension HTTP.Server.Responder.Arrival where Reader: ~Copyable, Writer: ~Copyable {
        struct State: ~Copyable {
            var messages: HTTP.Server.Responder.Messages<Reader>?
            var writer: Writer?
            var progress = Progress.arriving
            var count = 0
            var waited: Duration = .zero
            var over = false
            var expects: Bool
            var sealed = false
            var end: AsyncStream<Never>.Continuation?
            var answered = false
            var abandoned = false
        }
    }
#endif
