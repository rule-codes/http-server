#if Socket && !os(Windows)
    extension AsyncStream where Element == Never {
        func ended() async {
            var iterator = makeAsyncIterator()
            _ = await iterator.next()
        }
    }
#endif
