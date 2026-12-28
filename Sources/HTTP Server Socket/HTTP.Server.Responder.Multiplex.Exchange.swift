#if Socket && !os(Windows)
    import Addition
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex {
        struct Exchange {
            let declared: Int?
            var progress: Progress
            var expects: Bool
            var arrived: [Byte] = []
            var count = 0
            var taken = 0
            var sent = 0
            var owed = 0
            var waited: Duration = .zero
            var pieces: ArraySlice<Piece> = []
            var reader: AsyncStream<Never>.Continuation?
            var sender: AsyncStream<Void>.Continuation?
        }
    }

    extension HTTP.Server.Responder.Multiplex.Exchange {
        init(_ request: IETF.RFC.`9113`.Request, _ end: IETF.RFC.`9113`.Stream.End) {
            self.init(
                declared: request.headers[.contentLength].first.map { Int($0.text) ?? .max },
                progress: end == .ended ? .ended([]) : .arriving,
                expects: end == .open
                    && request.headers[.expect].contains { $0.text.lowercased() == "100-continue" }
            )
        }

        mutating func wait(for spent: Duration) {
            waited = HTTP.Server.Responder.sum(waited, spent)
        }

        mutating func wait(with sender: AsyncStream<Void>.Continuation) {
            self.sender = sender
            sent = 0
        }

        mutating func queue(_ more: [HTTP.Server.Responder.Multiplex.Piece]) {
            expects = false
            if pieces.isEmpty { pieces = more[...] } else { pieces += more }
        }

        mutating func arrive(_ data: IETF.RFC.`9113`.Frame.Data) {
            count = Addition.saturating(count, data.bytes.count)
            if data.end == .ended { end([]) }
        }

        mutating func end(_ trailers: IETF.RFC.`9110`.Message.Trailers) {
            if isArriving { progress = .ended(trailers) }
        }

        mutating func advance(by count: Int, leaving rest: ArraySlice<Byte>, _ end: IETF.RFC.`9113`.Stream.End) {
            sent = Addition.saturating(sent, count)
            _ = pieces.popFirst()
            if !rest.isEmpty { pieces = [.content(rest, end)] + pieces }
        }

        var isArriving: Bool {
            if case .arriving = progress { true } else { false }
        }

        var isEnded: Bool {
            if case .ended = progress { true } else { false }
        }

        var isWrong: Bool {
            declared.map { isEnded ? count != $0 : count > $0 } ?? false
        }
    }
#endif
