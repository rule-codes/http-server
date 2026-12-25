#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import Stream

    extension HTTP.Server.Responder {
        struct Discard: Sendable {}
    }

    extension HTTP.Server.Responder.Discard: Stream.Decoder {
        mutating func decode(_ input: Span<Byte>) throws(Never) -> sending Stream.Decoded<Void> {
            input.isEmpty ? .more(consumed: 0) : .message((), consumed: input.count)
        }

        mutating func end(_ rest: Span<Byte>) throws(Never) -> sending Void? {
            nil
        }
    }
#endif
