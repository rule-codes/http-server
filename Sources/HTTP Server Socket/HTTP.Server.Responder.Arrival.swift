#if Socket && !os(Windows)
    import Addition
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Stream
    import Synchronization

    extension HTTP.Server.Responder {
        final class Arrival<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>: Sendable where Reader.End == Void, Writer.End == Void {
            // SAFETY: the answer, what it reads and the connection's task take the reader and the writer out and put them back in one step each; no call waits while it holds the lock.
            let state: Mutex<State>

            let limit: Int

            let declared: Int?

            let pause: Duration

            let rate: HTTP.Server.Responder.Limits.Rate?

            let clock: any Clock.`Protocol`<Duration>

            init(
                _ line: consuming Line<Reader, Writer>,
                _ head: IETF.RFC.`9112`.Request.Head,
                limit: Int,
                pause: Duration,
                rate: HTTP.Server.Responder.Limits.Rate?,
                clock: some Clock.`Protocol`<Duration>
            ) {
                let expects =
                    head.length.hasBody && head.line.version >= IETF.RFC.`9112`.Version.value
                    && head.headers[.expect].contains { $0.text.lowercased() == "100-continue" }
                self.limit = limit
                self.pause = pause
                self.rate = rate
                self.clock = clock
                self.declared = head.length.fixed.map { Int(clamping: $0) }
                self.state = Mutex(State(messages: line.messages, writer: line.writer, expects: expects))
            }
        }
    }

    extension HTTP.Server.Responder.Arrival where Reader: ~Copyable, Writer: ~Copyable {
        var body: HTTP.Server.Body {
            HTTP.Server.Body(trailers: { self.trailers }, next: { () async throws(HTTP.Server.Body.Error) in try await self.next() })
        }

        var trailers: IETF.RFC.`9110`.Message.Trailers? {
            state.withLock { if case .ended(let trailers) = $0.progress { trailers } else { nil } }
        }

        var isOver: Bool { state.withLock { $0.over } }

        var isBroken: Bool {
            state.withLock { if case .broken = $0.progress { true } else { false } }
        }

        var refusal: IETF.RFC.`9110`.Status? {
            state.withLock { if case .broken(let status) = $0.progress { status } else { nil } }
        }

        func next() async throws(HTTP.Server.Body.Error) -> [Byte]? {
            guard var messages = try take() else { return nil }
            guard await invite() else {
                await give(messages, .broken(nil))
                throw .broken
            }
            let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
            do throws(Clock.Interruption<HTTP.Server.Responder.Messages<Reader>.Failure>) {
                event = try await awaited(&messages, on: clock)
            } catch {
                let cancelled = Task.isCancelled
                let status: IETF.RFC.`9110`.Status? =
                    switch error {
                    case .expired: .requestTimeout
                    case .failed(let failure): HTTP.Server.Responder.refusal(of: failure)
                    }
                await give(messages, cancelled ? .arriving : .broken(status))
                throw cancelled ? .cancelled : .broken
            }
            switch event {
            case .body(let bytes):
                let over = count(bytes.count)
                await give(messages, .arriving)
                if over { throw .tooLong(limit: limit) }
                return bytes

            case .end(let trailers):
                await give(messages, .ended(trailers))
                return nil

            case .head, nil:
                await give(messages, .broken(nil))
                throw .broken
            }
        }

        func drain() async {
            guard var messages = state.withLock({ $0.expects ? nil : $0.messages.take() }) else { return }
            let trailers = await discard(&messages, upTo: HTTP.Server.Responder.rest)
            await give(messages, trailers.map(Progress.ended) ?? (isOver ? .arriving : .broken(nil)))
        }

        func discard(_ messages: inout HTTP.Server.Responder.Messages<Reader>, upTo bound: Int) async -> IETF.RFC.`9110`.Message.Trailers? {
            var room = bound
            while true {
                let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
                do throws(Clock.Interruption<HTTP.Server.Responder.Messages<Reader>.Failure>) {
                    event = try await awaited(&messages, on: clock)
                } catch {
                    return nil
                }
                switch event {
                case .body(let bytes):
                    guard bytes.count <= room else { return nil }
                    room -= bytes.count
                    state.withLock { $0.count = Addition.saturating($0.count, bytes.count) }

                case .end(let trailers):
                    return trailers

                case .head, nil:
                    return nil
                }
            }
        }

        var connection: (server: IETF.RFC.`9112`.Connection.Server, buffered: Bool)? {
            state.withLock { state in
                guard let messages = state.messages.take() else { return nil }
                let found = (server: messages.decoder.requests.connection, buffered: messages.buffered > .zero)
                state.messages = consume messages
                return found
            }
        }

        var isAnswered: Bool { state.withLock { $0.answered } }

        var isAbandoned: Bool { state.withLock { $0.abandoned } }

        func answer() {
            state.withLock { $0.answered = true }
        }

        func abandon() {
            state.withLock { $0.abandoned = true }
        }

        func restore(_ messages: consuming HTTP.Server.Responder.Messages<Reader>) {
            var held: HTTP.Server.Responder.Messages<Reader>? = consume messages
            state.withLock { $0.messages = held.take() }
        }

        func writer() -> Writer? {
            state.withLock { state in
                state.sealed = state.sealed || state.expects
                return state.writer.take()
            }
        }

        func messages() -> HTTP.Server.Responder.Messages<Reader>? {
            state.withLock { state in
                state.sealed = true
                return state.messages.take()
            }
        }

        func unfinished() -> HTTP.Server.Responder.Messages<Reader>? {
            trailers == nil ? messages() : nil
        }

        func isRestSmall(within bound: Int) -> Bool {
            state.withLock { state in
                !state.expects && (declared.map { $0 <= Addition.saturating(state.count, bound) } ?? true)
            }
        }

        func end() -> AsyncStream<Never> {
            let (stream, continuation) = AsyncStream<Never>.pair()
            state.withLock { state in
                if case .arriving = state.progress { state.end = continuation } else { continuation.finish() }
            }
            return stream
        }
    }

    extension HTTP.Server.Responder.Arrival where Reader: ~Copyable, Writer: ~Copyable {
        private func awaited<Clocked: Clock.`Protocol`>(
            _ messages: inout HTTP.Server.Responder.Messages<Reader>,
            on clock: Clocked
        ) async throws(Clock.Interruption<HTTP.Server.Responder.Messages<Reader>.Failure>) -> IETF.RFC.`9112`.Connection.Server.Decoder.Event?
        where Clocked.Duration == Duration {
            let left = state.withLock { rate?.left(after: $0.count, waited: $0.waited) }
            let start = clock.now
            defer {
                let spent = clock.spent(since: start)
                state.withLock { $0.waited = HTTP.Server.Responder.sum($0.waited, spent) }
            }
            return try await clock.limited(to: left.map { min(pause, $0) } ?? pause) { () async throws(HTTP.Server.Responder.Messages<Reader>.Failure) in
                try await HTTP.Server.Responder.event(of: &messages)
            }
        }

        private func take() throws(HTTP.Server.Body.Error) -> HTTP.Server.Responder.Messages<Reader>? {
            try state.withLock { state throws(HTTP.Server.Body.Error) in
                if state.over { throw .tooLong(limit: limit) }
                switch state.progress {
                case .ended: return nil
                case .broken: throw .broken
                case .arriving: break
                }
                guard !state.sealed else { throw .closed }
                if let declared, declared > limit {
                    state.over = true
                    throw .tooLong(limit: limit)
                }
                guard let messages = state.messages.take() else { throw .closed }
                return messages
            }
        }

        private func invite() async -> Bool {
            guard state.withLock({ $0.expects }) else { return true }
            let taken = state.withLock { state in
                state.expects = false
                return state.writer.take()
            }
            guard var writer = taken else { return false }
            let proceed = HTTP.Server.Responder.proceed
            do throws(Writer.Failure) {
                try await writer.write(proceed.span)
            } catch {
                return false
            }
            var held: Writer? = consume writer
            state.withLock { $0.writer = held.take() }
            return true
        }

        private func count(_ more: Int) -> Bool {
            state.withLock { state in
                state.count = Addition.saturating(state.count, more)
                state.over = state.count > limit
                return state.over
            }
        }

        private func give(_ messages: consuming HTTP.Server.Responder.Messages<Reader>, _ progress: Progress) async {
            var held: HTTP.Server.Responder.Messages<Reader>? = consume messages
            let kept = state.withLock { state in
                state.progress = progress
                if case .arriving = progress {} else { state.end.take()?.finish() }
                guard !state.sealed else { return false }
                state.messages = held.take()
                return true
            }
            if !kept, let left = held.take() { await left.surrender().close() }
        }
    }
#endif
