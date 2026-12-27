#if Socket && !os(Windows)
    import Addition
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
            exchanges[id]?.pieces = pieces[...]
            if !turns.contains(id) { turns.append(id) }
            wake()
            return waiting(on: id)
        }

        mutating func moved(on id: IETF.RFC.`9113`.Stream.ID) -> AsyncStream<Void>? {
            guard let exchange = exchanges[id] else { return nil }
            guard !exchange.pieces.isEmpty else {
                let taken = waiting(on: id)
                exchanges[id]?.sender?.yield()
                return taken
            }
            return exchange.sent >= Self.share ? waiting(on: id) : nil
        }

        private mutating func waiting(on id: IETF.RFC.`9113`.Stream.ID) -> AsyncStream<Void> {
            let (taken, sender) = AsyncStream<Void>.pair()
            exchanges[id]?.sender = sender
            exchanges[id]?.sent = 0
            return taken
        }

        private mutating func fill() {
            var stalled = 0
            while engine.output.count < HTTP.Server.Responder.piece, stalled < turns.count, let id = turns.first {
                turns.removeFirst()
                stalled = isSent(on: id) ? 0 : stalled + 1
                if exchanges[id]?.isWaiting ?? false { turns.append(id) }
            }
        }

        private mutating func isSent(on id: IETF.RFC.`9113`.Stream.ID) -> Bool {
            guard let exchange = exchanges[id] else { return false }
            if exchange.invites {
                exchanges[id]?.invites = false
                return isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in
                    try engine.send(Self.proceed, on: id)
                }
            }
            guard let piece = exchange.pieces.first else { return false }
            let hasEnded: Bool
            switch piece {
            case .fields(let fields, let end):
                guard
                    isDone({ engine throws(IETF.RFC.`9113`.Connection.Error) in
                        try engine.send(fields, on: id, end: end)
                    })
                else {
                    abandon(id)
                    return false
                }
                _ = exchanges[id]?.pieces.popFirst()
                hasEnded = end == .ended

            case .content(let content, let end):
                var left = content.prefix(Self.share)
                let count = left.count
                let part = count == content.count ? end : .open
                guard
                    isDone({ engine throws(IETF.RFC.`9113`.Connection.Error) in
                        try engine.send(&left, on: id, end: part)
                    })
                else {
                    abandon(id)
                    return false
                }
                let sent = max(0, count - left.count)
                guard sent > 0 || content.isEmpty else { return false }
                exchanges[id]?.sent = Addition.saturating(exchange.sent, sent)
                let rest = content.dropFirst(sent)
                if rest.isEmpty {
                    _ = exchanges[id]?.pieces.popFirst()
                } else {
                    exchanges[id]?.pieces[exchange.pieces.startIndex] = .content(rest, end)
                }
                hasEnded = rest.isEmpty && end == .ended
            }
            if exchanges[id]?.pieces.isEmpty ?? false {
                let sender = exchanges[id]?.sender.take()
                sender?.yield()
                sender?.finish()
            }
            if hasEnded { conclude(id) }
            return true
        }

        private mutating func conclude(_ id: IETF.RFC.`9113`.Stream.ID) {
            if engine.state(of: id) != .closed {
                isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in try engine.reset(id, .none) }
            }
            remove(id)
        }
    }
#endif
