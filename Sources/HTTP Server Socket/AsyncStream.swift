#if Socket && !os(Windows)
    extension AsyncStream {
        static func pair() -> (stream: Self, continuation: Continuation) {
            makeStream()
        }
    }
#endif
