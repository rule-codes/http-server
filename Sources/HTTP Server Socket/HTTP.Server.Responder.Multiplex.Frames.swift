#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import Stream

    extension HTTP.Server.Responder.Multiplex {
        struct Frames: Sendable {
            let multiplex: HTTP.Server.Responder.Multiplex
        }
    }

    extension HTTP.Server.Responder.Multiplex.Frames: Stream.Decoder {
        mutating func decode(_ input: Span<Byte>) throws(Never) -> sending Stream.Decoded<Void> {
            guard !input.isEmpty else { return .more(consumed: 0) }
            let taken = multiplex.receive(input)
            return taken == 0 ? .more(consumed: 0) : .message((), consumed: taken)
        }

        mutating func end(_ rest: Span<Byte>) throws(Never) -> sending Void? {
            nil
        }
    }
#endif
