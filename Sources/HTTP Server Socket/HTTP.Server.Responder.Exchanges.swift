#if Socket && !os(Windows)
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder {
        final class Exchanges: Sendable {
            // SAFETY: the accept loop, each connection's task, the stop and its timers read and change the phases together; a stop must see every task and cancel the idle ones in one step, and no call waits while it holds the lock.
            let state = Mutex(State())

            let clock: any Clock.`Protocol`<Duration>

            init(on clock: some Clock.`Protocol`<Duration>) {
                self.clock = clock
            }
        }
    }

    extension HTTP.Server.Responder.Exchanges {

        func start(_ work: @escaping @Sendable (Int) async -> Void) {
            state.withLock { state in
                let id = state.next
                state.next += 1
                state.phases[id] = .idle
                state.tasks[id] = Task {
                    await work(id)
                    self.end(id)
                }
            }
        }

        var stopping: Bool {
            state.withLock { $0.stopping }
        }

        func idle(_ id: Int) -> Bool {
            state.withLock { state in
                state.phases[id] = .idle
                return !state.stopping
            }
        }

        func busy(_ id: Int) -> Bool {
            state.withLock { state in
                guard !state.stopping else { return false }
                state.phases[id] = .busy
                return true
            }
        }

        func streaming(_ id: Int) {
            let task = state.withLock { state in
                state.phases[id] = .streaming
                return state.streaming && !state.expired ? nil : state.tasks[id]
            }
            task?.cancel()
        }

        func switched(_ id: Int) -> AsyncStream<Never> {
            let (stop, continuation) = AsyncStream<Never>.makeStream()
            let task = state.withLock { state in
                state.phases[id] = .switched
                if state.stopping { continuation.finish() } else { state.stops[id] = continuation }
                return state.expired ? state.tasks[id] : nil
            }
            task?.cancel()
            return stop
        }

        func drain(within grace: Duration?) {
            let idle = state.withLock { state in
                state.stopping = true
                let idle = state.tasks(in: .idle)
                for stop in state.stops.values { stop.finish() }
                state.stops = [:]
                guard let grace else { return idle }
                state.timers.append(
                    Task {
                        do {
                            try await self.clock.sleep(for: grace)
                        } catch {
                            return
                        }
                        self.expire()
                    }
                )
                return idle
            }
            for task in idle { task.cancel() }
        }

        func stop(within grace: Duration?) {
            let streaming = state.withLock { state in
                state.streaming = false
                return state.tasks(in: .streaming)
            }
            for task in streaming { task.cancel() }
            drain(within: grace)
        }

        func expire() {
            let tasks = state.withLock { state in
                state.stopping = true
                state.expired = true
                return Array(state.tasks.values)
            }
            for task in tasks { task.cancel() }
        }

        func ended() async {
            while let task = state.withLock({ $0.tasks.values.first }) { await task.value }
            let timers = state.withLock { state in
                defer { state.timers = [] }
                return state.timers
            }
            for timer in timers {
                timer.cancel()
                await timer.value
            }
        }

        func room(below limit: Int) async {
            let (freed, continuation) = AsyncStream<Void>.makeStream()
            let isFull = state.withLock { state in
                guard state.tasks.count >= limit else { return false }
                state.freed = continuation
                return true
            }
            guard isFull else { return }
            for await _ in freed { return }
        }

        private func end(_ id: Int) {
            state.withLock { state in
                state.freed.take()?.yield()
                state.phases[id] = nil
                state.tasks[id] = nil
                state.stops[id] = nil
            }
        }
    }
#endif
