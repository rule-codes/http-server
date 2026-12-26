#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_9112
    import Stream

    extension HTTP.Server.Responder {
        struct Decoder: Sendable {
            var requests = IETF.RFC.`9112`.Connection.Server.Decoder()
            var preface: [Byte] = []
            var isBegun = false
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
            if !preface.isEmpty {
                let count = min(input.count, preface.count)
                if (0..<count).allSatisfy({ input[$0] == preface[$0] }) {
                    return count == preface.count ? .message(.multiplexed, consumed: 0) : .more(consumed: 0)
                }
                preface = []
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
