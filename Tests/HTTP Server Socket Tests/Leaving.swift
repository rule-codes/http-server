#if Socket && !os(Windows)
    import Async_Promise

    final class Leaving: Sendable {
        let gate: Async.Gate

        init(gate: Async.Gate) {
            self.gate = gate
        }

        deinit { gate.open() }
    }
#endif
