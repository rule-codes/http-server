#if Socket && !os(Windows)
    import Clock_Concurrency
    import Synchronization

    final class Moved: Clock.`Protocol`, Sendable {
        typealias Instant = Clock.Test.Instant

        private let test = Clock.Test()

        private let start = Clock.Test().now

        // SAFETY: a Mutex, not an actor: it guards only short reads and inserts of this record, none across an await.
        private let asked = Mutex<[Instant: Record]>([:])

        var now: Instant { test.now }

        func sleep(until deadline: Instant, tolerance: Duration?) async throws {
            record(deadline).sleeps.yield()
            asked.withLock { $0[deadline]?.sleepers += 1 }
            defer { asked.withLock { $0[deadline]?.sleepers -= 1 } }
            try await test.sleep(until: deadline, tolerance: tolerance)
        }

        func awaited(in seconds: ClosedRange<Int>) -> Int? {
            asked.withLock { asked in
                seconds.first { asked[start.advanced(by: .seconds($0))]?.sleepers ?? 0 > 0 }
            }
        }

        func awaits(_ seconds: Int, times: Int = 1) async {
            await awaits(.seconds(seconds), times: times)
        }

        func awaits(_ elapsed: Duration, times: Int = 1) async {
            var sleeps = record(start.advanced(by: elapsed)).slept.makeAsyncIterator()
            for _ in 0..<times { _ = await sleeps.next() }
        }

        func advance(_ seconds: Int) async {
            await advance(by: .seconds(seconds))
        }

        func advance(by duration: Duration) async {
            await test.advance(by: duration)
        }

        private func record(_ deadline: Instant) -> Record {
            asked.withLock { asked in
                if let record = asked[deadline] { return record }
                let (slept, sleeps) = AsyncStream<Void>.makeStream()
                let record = Record(slept: slept, sleeps: sleeps)
                asked[deadline] = record
                return record
            }
        }
    }

    extension Moved {
        struct Record: Sendable {
            let slept: AsyncStream<Void>

            let sleeps: AsyncStream<Void>.Continuation

            var sleepers = 0
        }
    }
#endif
