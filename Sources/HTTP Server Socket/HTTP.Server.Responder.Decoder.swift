#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_9112
    import Stream

    extension HTTP.Server.Responder {
        struct Decoder: Sendable {
            var requests = IETF.RFC.`9112`.Connection.Server.Decoder()
            private var isBegun = false
        }
    }

    extension HTTP.Server.Responder.Decoder: Stream.Decoder {
        mutating func decode(
            _ input: Span<Byte>
        ) throws(IETF.RFC.`9112`.Connection.Server.Decoder.Error) -> sending Stream.Decoded<Event> {
            if !isBegun, !input.isEmpty {
                isBegun = true
                return .message(.begun, consumed: 0)
            }
            switch try requests.decode(input) {
            case .message(let event, let consumed):
                if case .end = event { isBegun = false }
                return .message(.request(event), consumed: consumed)

            case .more(let consumed):
                return .more(consumed: consumed)

            case .skipped(let consumed):
                return .skipped(consumed: consumed)
            }
        }

        mutating func end(
            _ rest: Span<Byte>
        ) throws(IETF.RFC.`9112`.Connection.Server.Decoder.Error) -> sending Event? {
            try requests.end(rest).map(Event.request)
        }
    }
#endif
