#if Socket && !os(Windows)
    import Clock_Concurrency

    extension Clock.`Protocol` where Duration == Swift.Duration {
        func spent(since start: Instant) -> Duration {
            start.duration(to: now)
        }

        func pause(for limit: Duration) async {
            do {
                try await sleep(for: limit)
            } catch {}
        }
    }
#endif
