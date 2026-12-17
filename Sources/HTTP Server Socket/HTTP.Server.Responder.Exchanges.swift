#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder {
        final class Exchanges: Sendable {
            // swift-linter:disable:next lock without reason
            // REASON: the accept loop, each connection's task and the stop read and change the phases together; a stop must see every task and cancel the idle ones in one step, and no call waits while it holds the lock.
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

        func stop() async {
            let tasks = state.withLock { state in
                state.stopping = true
                for (id, phase) in state.phases where phase != .busy {
                    state.tasks[id]?.cancel()
                }
                return Array(state.tasks.values)
            }
            for task in tasks { await task.value }
        }

        private func end(_ id: Int) {
            state.withLock { state in
                state.phases[id] = nil
                state.tasks[id] = nil
            }
        }
    }
#endif
