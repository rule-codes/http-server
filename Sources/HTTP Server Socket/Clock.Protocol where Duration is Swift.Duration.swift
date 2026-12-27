#if Socket && !os(Windows)
    import Clock_Concurrency
    import HTTP
    import HTTP_Server

    extension Clock.`Protocol` where Duration == Swift.Duration {
        func instant(after limit: Duration) -> Instant {
            now.advanced(by: max(.zero, min(limit, HTTP.Server.longest)))
        }

        func spent(since start: Instant) -> Duration {
            start.duration(to: now)
        }

        func pause(for limit: Duration) async -> Bool {
            do {
                try await sleep(until: instant(after: limit), tolerance: nil)
            } catch {
                return false
            }
            return true
        }

        func limited<Value: ~Copyable, Failure: Swift.Error>(
            to limit: Duration,
            _ work: nonisolated(nonsending) () async throws(Failure) -> Value
        ) async throws(Clock.Interruption<Failure>) -> Value {
            try await limited(by: instant(after: limit), work)
        }

        func limited<Value: ~Copyable, Failure: Swift.Error>(
            by instant: Instant,
            _ work: nonisolated(nonsending) () async throws(Failure) -> Value
        ) async throws(Clock.Interruption<Failure>) -> Value {
            try await within(.at(instant), work)
        }
    }
#endif
