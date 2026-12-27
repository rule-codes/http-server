#if Socket && !os(Windows)
    import Addition
    import HTTP
    import HTTP_Server
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex {
        struct State {
            var engine: IETF.RFC.`9113`.Connection
            var stage = Stage.running
            var stopping = false
            var exchanges: [IETF.RFC.`9113`.Stream.ID: Exchange] = [:]
            var tasks: [IETF.RFC.`9113`.Stream.ID: Task<Void, Never>] = [:]
            var turns: [IETF.RFC.`9113`.Stream.ID] = []
            var owed = 0
            var faults: UInt32 = 0
            var refusals = 0
            var since: Duration = .zero
            var end: Duration?
            var writer: AsyncStream<Never>.Continuation?
            var idler: AsyncStream<Never>.Continuation?
            var signals: [Signal] = []
            let most: Int
            let silence: Duration
            let elapsed: @Sendable () -> Duration
        }
    }

    extension HTTP.Server.Responder.Multiplex.State {
        @discardableResult
        mutating func isDone(
            _ act: (inout IETF.RFC.`9113`.Connection) throws(IETF.RFC.`9113`.Connection.Error) -> Void
        ) -> Bool {
            do throws(IETF.RFC.`9113`.Connection.Error) {
                try act(&engine)
                return true
            } catch {
                return false
            }
        }

        mutating func leave(_ code: IETF.RFC.`9113`.Error.Code) {
            isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in try engine.goaway(code) }
            finish()
        }

        mutating func finish() {
            guard stage == .running else { return }
            stage = .ending
            for id in Array(exchanges.keys) { abandon(id) }
            wake()
        }

        mutating func wake() {
            if let writer = writer.take() { signals.append(.ended(writer)) }
        }

        mutating func idle() {
            if let idler = idler.take() { signals.append(.ended(idler)) }
        }

        mutating func drain() {
            if stage == .running {
                stopping = true
                isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in try engine.goaway() }
                wake()
            }
        }

        mutating func reset(_ id: IETF.RFC.`9113`.Stream.ID, _ code: IETF.RFC.`9113`.Error.Code) {
            isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in try engine.reset(id, code) }
            abandon(id)
            wake()
        }

        mutating func fault(_ id: IETF.RFC.`9113`.Stream.ID, _ code: IETF.RFC.`9113`.Error.Code) {
            refusals += 1
            reset(id, code)
            let now = elapsed()
            if HTTP.Server.Responder.difference(now, since) >= engine.limits.period {
                since = now
                faults = 0
            }
            faults += 1
            if faults > engine.limits.resets { leave(.enhanceYourCalm) }
        }

        mutating func abandon(_ id: IETF.RFC.`9113`.Stream.ID) {
            if let task = tasks[id] { signals.append(.cancelled(task)) }
            remove(id)
        }

        mutating func remove(_ id: IETF.RFC.`9113`.Stream.ID) {
            guard let exchange = exchanges.removeValue(forKey: id) else { return }
            if let reader = exchange.reader { signals.append(.ended(reader)) }
            if let sender = exchange.sender { signals.append(.gone(sender)) }
            turns.removeAll { $0 == id }
            credit(exchange.arrived.count)
            guard exchanges.isEmpty else { return }
            end = HTTP.Server.Responder.sum(elapsed(), silence)
            idle()
            if stopping { wake() }
        }
    }

    extension HTTP.Server.Responder.Multiplex.State {
        mutating func credit(_ count: Int) {
            owed = credited(Addition.saturating(owed, count), on: .connection)
        }

        mutating func credit(_ count: Int, on id: IETF.RFC.`9113`.Stream.ID) {
            credit(count)
            guard let exchange = exchanges[id], exchange.isArriving else { return }
            let owed = credited(Addition.saturating(exchange.owed, count), on: id)
            exchanges[id]?.owed = owed
        }

        private mutating func credited(_ owed: Int, on id: IETF.RFC.`9113`.Stream.ID) -> Int {
            guard
                let window = engine.receivingWindow(of: id),
                Int64(owed) >= window.available,
                let increment = UInt32(exactly: owed).flatMap(
                    IETF.RFC.`9113`.Frame.Window.Increment.init(rawValue:)
                ),
                isDone({ engine throws(IETF.RFC.`9113`.Connection.Error) in
                    try engine.credit(increment, on: id)
                })
            else { return owed }
            wake()
            return 0
        }
    }

    extension HTTP.Server.Responder.Multiplex.State {
        mutating func read(
            _ id: IETF.RFC.`9113`.Stream.ID,
            upTo limit: Int,
            _ limits: HTTP.Server.Responder.Limits
        ) -> HTTP.Server.Responder.Multiplex.Reading {
            guard let exchange = exchanges[id], exchange.reader == nil else { return .failed(.closed) }
            switch exchange.progress {
            case .over: return .failed(.tooLong(limit: limit))
            case .late: return .failed(.broken)
            case .arriving, .ended: break
            }
            let count = exchange.arrived.count
            guard max(Addition.saturating(exchange.taken, count), exchange.declared ?? 0) <= limit else {
                exchanges[id]?.progress = .over
                return .failed(.tooLong(limit: limit))
            }
            guard count == 0 else {
                exchanges[id]?.arrived = []
                exchanges[id]?.taken = Addition.saturating(exchange.taken, count)
                credit(count, on: id)
                return .bytes(exchange.arrived)
            }
            guard !exchange.isEnded else { return .ended }
            if exchange.expects { invite(on: id) }
            let (arrived, reader) = AsyncStream<Never>.pair()
            exchanges[id]?.reader = reader
            let left = limits.rate?.left(after: exchange.taken, waited: exchange.waited)
            return .wait(arrived, within: left.map { min(limits.pause, $0) } ?? limits.pause)
        }
    }
#endif
