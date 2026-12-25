#if Socket && !os(Windows)
    public import Cardinal
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder {
        public struct Limits: Sendable, Equatable {
            public var head: Duration

            public var silence: Duration

            public var pause: Duration

            public var connections: Cardinal

            public init(
                head: Duration = .seconds(60),
                silence: Duration = .seconds(75),
                pause: Duration = .seconds(60),
                connections: Cardinal = Cardinal(UInt(4_096))
            ) {
                self.head = head
                self.silence = silence
                self.pause = pause
                self.connections = connections
            }
        }
    }
#endif
