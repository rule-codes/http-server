#if Socket && !os(Windows)
    public import Cardinal
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder.Limits {
        public struct Rate: Sendable, Hashable {
            public var grace: Duration

            public var bytes: Cardinal

            public init(grace: Duration = .seconds(20), bytes: Cardinal = Cardinal(UInt(500))) {
                self.grace = grace
                self.bytes = bytes
            }
        }
    }

    extension HTTP.Server.Responder.Limits.Rate {
        func left(after count: Int, waited: Duration) -> Duration? {
            guard bytes > .zero else { return nil }
            return max(.zero, max(grace, .seconds(count) / Int(clamping: bytes)) - waited)
        }
    }
#endif
