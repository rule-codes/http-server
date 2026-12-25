#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder {
        final class Exchanges: Sendable {
            // SAFETY: the accept loop, each connection's task and the stop read and change the phases together; a stop must see every task and cancel the idle ones in one step, and no call waits while it holds the lock.
            let state = Mutex(State())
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
            state.withLock { state in
                state.phases[id] = .streaming
                if state.stopping { state.tasks[id]?.cancel() }
            }
        }

        func switched(_ id: Int) -> AsyncStream<Never> {
            let (stop, continuation) = AsyncStream<Never>.makeStream()
            state.withLock { state in
                state.phases[id] = .switched
                if state.stopping { continuation.finish() } else { state.stops[id] = continuation }
                if state.expired { state.tasks[id]?.cancel() }
            }
            return stop
        }

        func stop(within grace: Duration) async {
            let tasks = state.withLock { state in
                state.stopping = true
                for (id, phase) in state.phases where phase == .idle || phase == .streaming {
                    state.tasks[id]?.cancel()
                }
                for stop in state.stops.values { stop.finish() }
                state.stops = [:]
                return Array(state.tasks.values)
            }
            let late = Task {
                do {
                    try await ContinuousClock().sleep(for: grace)
                } catch {
                    return
                }
                expire()
            }
            for task in tasks { await task.value }
            late.cancel()
            await late.value
        }

        private func expire() {
            state.withLock { state in
                state.expired = true
                for (id, phase) in state.phases where phase == .switched {
                    state.tasks[id]?.cancel()
                }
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
