#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_7541
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex.State {
        static var share: Int { 16_384 }

        static let proceed = [
            IETF.RFC.`7541`.Field(
                IETF.RFC.`9113`.Field(name: IETF.RFC.`9113`.Field.Pseudo.status.name, value: "100")
            )
        ]

        mutating func write() -> HTTP.Server.Responder.Multiplex.Writing {
            if stage == .running { fill() }
            let bytes = engine.takeOutput()
            guard bytes.isEmpty else { return .bytes(bytes) }
            if stopping, exchanges.isEmpty { finish() }
            guard stage == .running else { return .ended }
            let (woken, writer) = AsyncStream<Never>.pair()
            self.writer = writer
            return .wait(woken)
        }

        mutating func send(
            _ pieces: [HTTP.Server.Responder.Multiplex.Piece],
            on id: IETF.RFC.`9113`.Stream.ID
        ) -> AsyncStream<Void>? {
            guard exchanges[id] != nil else { return nil }
            exchanges[id]?.expects = false
            queue(pieces, on: id)
            return waiting(on: id)
        }

        mutating func invite(on id: IETF.RFC.`9113`.Stream.ID) {
            exchanges[id]?.expects = false
            queue([.fields(Self.proceed, .open)], on: id)
        }

        private mutating func queue(_ pieces: [HTTP.Server.Responder.Multiplex.Piece], on id: IETF.RFC.`9113`.Stream.ID) {
            exchanges[id]?.pieces += pieces
            if !turns.contains(id) { turns.append(id) }
            wake()
        }

        mutating func moved(on id: IETF.RFC.`9113`.Stream.ID) -> AsyncStream<Void>? {
            guard let exchange = exchanges[id], exchange.sent >= Self.share || exchange.pieces.isEmpty else { return nil }
            return waiting(on: id)
        }

        private mutating func waiting(on id: IETF.RFC.`9113`.Stream.ID) -> AsyncStream<Void> {
            let (taken, sender) = AsyncStream<Void>.pair()
            exchanges[id]?.sender = sender
            exchanges[id]?.sent = 0
            settle(on: id)
            return taken
        }

        private mutating func settle(on id: IETF.RFC.`9113`.Stream.ID) {
            if exchanges[id]?.pieces.isEmpty == true, let sender = exchanges[id]?.sender.take() {
                signals.append(.sent(sender))
            }
        }

        private mutating func fill() {
            var stalled = 0
            while engine.output.count < HTTP.Server.Responder.piece, stalled < turns.count,
                let id = turns.first, let piece = exchanges[id]?.pieces.first
            {
                turns.removeFirst()
                stalled = isSent(piece, on: id) ? 0 : stalled + 1
                if exchanges[id]?.pieces.isEmpty == false { turns.append(id) }
            }
        }

        private mutating func isSent(
            _ piece: HTTP.Server.Responder.Multiplex.Piece,
            on id: IETF.RFC.`9113`.Stream.ID
        ) -> Bool {
            let hasEnded: Bool
            switch piece {
            case .fields(let fields, let end):
                attempt { engine throws(IETF.RFC.`9113`.Connection.Error) in
                    try engine.send(fields, on: id, end: end)
                }
                _ = exchanges[id]?.pieces.popFirst()
                hasEnded = end == .ended

            case .content(let content, let end):
                var left = content.prefix(Self.share)
                let count = left.count
                let part = count == content.count ? end : .open
                attempt { engine throws(IETF.RFC.`9113`.Connection.Error) in
                    try engine.send(&left, on: id, end: part)
                }
                let sent = max(0, count - left.count)
                guard sent > 0 || content.isEmpty else { return false }
                let rest = content.dropFirst(sent)
                exchanges[id]?.advance(by: sent, leaving: rest, end)
                hasEnded = rest.isEmpty && end == .ended
            }
            settle(on: id)
            if hasEnded { conclude(id) }
            return true
        }

        private mutating func conclude(_ id: IETF.RFC.`9113`.Stream.ID) {
            if engine.state(of: id) != .closed {
                attempt { engine throws(IETF.RFC.`9113`.Connection.Error) in try engine.reset(id, .none) }
            }
            remove(id)
        }
    }
#endif
