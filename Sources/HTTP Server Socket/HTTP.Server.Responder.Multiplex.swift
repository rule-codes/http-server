#if Socket && !os(Windows)
    import Addition
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9113
    import Stream
    import Synchronization

    extension HTTP.Server.Responder {
        final class Multiplex: Sendable {
            // SAFETY: the connection's reader and writer, the task of each stream and a cancellation, which is synchronous, change the streams, their windows and what waits for them in one step each; no call waits while it holds the lock, and change(_:) wakes and cancels tasks only once it is free, for a cancellation holds the lock of its task while it waits for this one.
            let state: Mutex<State>

            let responder: HTTP.Server.Responder

            let facts: Facts

            init(
                for responder: HTTP.Server.Responder,
                _ facts: Facts,
                elapsed: @escaping @Sendable () -> Duration
            ) throws(IETF.RFC.`9113`.Connection.Error) {
                let multiplexing = responder.multiplexing
                let streams = Int(clamping: multiplexing.settings.maximumConcurrentStreams ?? multiplexing.limits.streams)
                var state = State(
                    engine: try IETF.RFC.`9113`.Connection(
                        role: .server,
                        settings: multiplexing.settings,
                        limits: multiplexing.limits
                    ),
                    end: responder.limits.head,
                    most: Addition.saturating(streams, streams),
                    silence: responder.limits.silence,
                    elapsed: elapsed
                )
                if let widening = multiplexing.widening {
                    state.isDone { engine throws(IETF.RFC.`9113`.Connection.Error) in
                        try engine.credit(widening, on: .connection)
                    }
                }
                self.responder = responder
                self.facts = facts
                self.state = Mutex(state)
            }
        }
    }

    extension HTTP.Server.Responder.Multiplex {
        static let held = Cardinal(UInt(16_793_600))

        private func change<Value: Sendable>(_ body: (inout State) -> Value) -> Value {
            let (value, signals) = state.withLock { state in
                let value = body(&state)
                defer { state.signals = [] }
                return (value, state.signals)
            }
            for signal in signals { signal.send() }
            return value
        }

        func drain() {
            change { $0.drain() }
        }

        func cut() {
            change { $0.finish() }
        }

        func finished(_ id: IETF.RFC.`9113`.Stream.ID) {
            state.withLock { $0.tasks[id] = nil }
        }

        func ended() async {
            while let task = state.withLock({ $0.tasks.values.first }) { await task.value }
        }

        func reset(_ id: IETF.RFC.`9113`.Stream.ID, _ code: IETF.RFC.`9113`.Error.Code) {
            change { $0.reset(id, code) }
        }

        func isOpen(_ id: IETF.RFC.`9113`.Stream.ID) -> Bool {
            state.withLock { $0.exchanges[id] != nil }
        }
    }

    extension HTTP.Server.Responder.Multiplex {
        func receive(_ input: borrowing Span<Byte>) -> Int {
            let (taken, refusals) = change { state in
                let taken = state.receive(input, for: self)
                defer { state.refusals = 0 }
                return (taken, state.refusals)
            }
            for _ in stride(from: 0, to: refusals, by: 1) { responder.log(.refused(method: "", path: "")) }
            return taken
        }

        func read<Reader: Stream.Reader & ~Copyable, Clocked: Clock.`Protocol`>(
            from reader: consuming Reader,
            on clock: Clocked
        ) async where Reader.End == Void, Clocked.Duration == Duration {
            var frames = Stream.Messages(
                reader,
                Frames(multiplex: self),
                limit: Self.held,
                piece: Cardinal(UInt(State.share))
            )
            var isOpen = true
            while isOpen {
                do throws(Clock.Interruption<Stream.Messages<Reader, Frames>.Failure>) {
                    isOpen =
                        try await clock.within(
                            deadline: { await self.deadline(on: clock) },
                            work: { () async throws(Stream.Messages<Reader, Frames>.Failure) in
                                try await frames.next()
                            }
                        ) != nil
                } catch {
                    isOpen = if case .expired = error { isKept() } else { false }
                }
            }
            cut()
            await frames.surrender().close()
        }

        private func deadline<Clocked: Clock.`Protocol`>(
            on clock: Clocked
        ) async
            -> Clock.Deadline<Clocked.Instant> where Clocked.Duration == Duration
        {
            while !Task.isCancelled {
                let (idle, idler) = AsyncStream<Never>.pair()
                let left = state.withLock { state -> Duration? in
                    state.idler = idler
                    guard let end = state.end, state.stage != .ending else { return nil }
                    let left = HTTP.Server.Responder.difference(end, state.elapsed())
                    return state.stage == .over ? min(left, HTTP.Server.Responder.silence) : left
                }
                if let left {
                    let instant = clock.instant(after: left)
                    if await isLate(idle, by: instant, on: clock) { return .at(instant) }
                } else {
                    await idle.ended()
                }
            }
            return .never
        }

        private func isLate<Clocked: Clock.`Protocol`>(
            _ end: AsyncStream<Never>,
            by instant: Clocked.Instant,
            on clock: Clocked
        ) async -> Bool where Clocked.Duration == Duration {
            do throws(Clock.Interruption<CancellationError>) {
                try await clock.limited(by: instant) { () async throws(CancellationError) in
                    await end.ended()
                    if Task.isCancelled { throw CancellationError() }
                }
            } catch {
                if case .expired = error { return true }
            }
            return false
        }

        private func isKept() -> Bool {
            change { state in
                if state.stage == .running, state.end != nil { state.leave(.none) }
                return state.stage != .over
            }
        }

        func written() {
            let rest = responder.deadline ?? HTTP.Server.Responder.deadline
            change { state in
                state.finish()
                state.stage = .over
                state.end = HTTP.Server.Responder.sum(state.elapsed(), rest)
                state.idle()
            }
        }
    }

    extension HTTP.Server.Responder.Multiplex {
        func body(of id: IETF.RFC.`9113`.Stream.ID, upTo limit: Int) -> HTTP.Server.Body {
            HTTP.Server.Body(
                trailers: { self.trailers(of: id) },
                next: { () async throws(HTTP.Server.Body.Error) in try await self.next(on: id, upTo: limit)
                }
            )
        }

        private func trailers(of id: IETF.RFC.`9113`.Stream.ID) -> IETF.RFC.`9110`.Message.Trailers? {
            state.withLock {
                if case .ended(let trailers) = $0.exchanges[id]?.progress { trailers } else { nil }
            }
        }

        func refusal(of id: IETF.RFC.`9113`.Stream.ID) -> IETF.RFC.`9110`.Status? {
            state.withLock { state in
                switch state.exchanges[id]?.progress {
                case .over: .contentTooLarge
                case .late: .requestTimeout
                case .arriving, .ended, nil: nil
                }
            }
        }

        func next(
            on id: IETF.RFC.`9113`.Stream.ID,
            upTo limit: Int
        ) async throws(HTTP.Server.Body
            .Error) -> [Byte]?
        {
            while true {
                if Task.isCancelled { throw .cancelled }
                switch change({ $0.read(id, upTo: limit, responder.limits) }) {
                case .bytes(let bytes): return bytes
                case .ended: return nil
                case .failed(let error): throw error

                case .wait(let arrived, let left):
                    try await wait(for: arrived, within: left, on: id, by: responder.clock)
                }
            }
        }

        private func wait<Clocked: Clock.`Protocol`>(
            for arrived: AsyncStream<Never>,
            within left: Duration,
            on id: IETF.RFC.`9113`.Stream.ID,
            by clock: Clocked
        ) async throws(HTTP.Server.Body.Error) where Clocked.Duration == Duration {
            let start = clock.now
            let isLate = await isLate(arrived, by: clock.instant(after: left), on: clock)
            let spent = clock.spent(since: start)
            state.withLock { state in
                state.exchanges[id]?.reader = nil
                state.exchanges[id]?.wait(for: spent)
                if isLate, state.exchanges[id]?.isArriving == true {
                    state.exchanges[id]?.progress = .late
                }
            }
            if Task.isCancelled { throw .cancelled }
            if isLate { throw .broken }
        }
    }

    extension HTTP.Server.Responder.Multiplex {
        func write<Writer: Stream.Writer & ~Copyable & Sendable>(to writer: consuming Writer) async
        where Writer.End == Void {
            var writer = writer
            var isWhole = true
            while isWhole, let bytes = await outgoing() {
                isWhole = await responder.isWritten(bytes, to: &writer)
            }
            if !isWhole { cut() }
            await responder.end(writer, isWhole: isWhole && !Task.isCancelled)
            written()
        }

        private func outgoing() async -> [Byte]? {
            while true {
                switch change({ $0.write() }) {
                case .bytes(let bytes): return bytes
                case .ended: return nil
                case .wait(let woken): await woken.ended()
                }
                if Task.isCancelled { cut() }
            }
        }

        func send(
            _ pieces: [Piece],
            on id: IETF.RFC.`9113`.Stream.ID
        ) async
            -> HTTP.Server.Responder.Outcome
        {
            guard var taken = change({ $0.send(pieces, on: id) }) else { return .gone }
            while true {
                do throws(Clock.Interruption<CancellationError>) {
                    try await responder.clock.limited(to: responder.limits.write) { [taken] () async throws(CancellationError) in
                        for await _ in taken { return }
                        throw CancellationError()
                    }
                    return .whole
                } catch {
                    guard case .expired = error, isOpen(id) else { return .gone }
                    guard let more = change({ $0.moved(on: id) }) else {
                        reset(id, .cancel)
                        return .expired
                    }
                    taken = more
                }
            }
        }

        func deliver(
            _ answer: IETF.RFC.`9110`.Message.Response<[Byte]>,
            answering method: IETF.RFC.`9110`.Method,
            on id: IETF.RFC.`9113`.Stream.ID
        ) async -> HTTP.Server.Responder.Outcome? {
            let delivery = HTTP.Server.Responder.Delivery(
                of: answer.status,
                answering: method,
                version: facts.version
            )
            guard let parcel = Parcel(answer, delivery) else { return nil }
            return await deliver(parcel, on: id)
        }

        private func deliver(
            _ parcel: Parcel,
            on id: IETF.RFC.`9113`.Stream.ID
        ) async
            -> HTTP.Server.Responder.Outcome
        {
            var rest = parcel.content[...]
            let end: IETF.RFC.`9113`.Stream.End = parcel.trailers.isEmpty ? .ended : .open
            var pieces = [Piece.fields(parcel.head, rest.isEmpty ? end : .open)]
            while true {
                let part = rest.prefix(HTTP.Server.Responder.piece)
                rest = rest.dropFirst(HTTP.Server.Responder.piece)
                if !part.isEmpty { pieces.append(.content(part, rest.isEmpty ? end : .open)) }
                if rest.isEmpty, !parcel.trailers.isEmpty {
                    pieces.append(.fields(parcel.trailers, .ended))
                }
                let outcome = await send(pieces, on: id)
                guard outcome == .whole, !rest.isEmpty else { return outcome }
                pieces = []
            }
        }
    }
#endif
