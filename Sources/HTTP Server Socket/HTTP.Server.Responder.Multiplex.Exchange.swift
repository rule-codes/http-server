#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex {
        struct Exchange {
            let declared: Int?
            var progress: Progress
            var expects: Bool
            var invites = false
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
            let length: IETF.RFC.`9110`.Content.Length?
            do throws(IETF.RFC.`9110`.Content.Length.Error) {
                length = try IETF.RFC.`9110`.Content.Length(request.headers)
            } catch {
                length = nil
            }
            self.init(
                declared: length.map { Int(clamping: $0.count) },
                progress: end == .ended ? .ended([]) : .arriving,
                expects: end == .open
                    && request.headers[.expect].contains { $0.text.lowercased() == "100-continue" }
            )
        }

        mutating func wait(for spent: Duration) {
            waited = HTTP.Server.Responder.sum(waited, spent)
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

        var isWaiting: Bool { invites || !pieces.isEmpty }
    }
#endif
