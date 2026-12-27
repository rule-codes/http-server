#if Socket && !os(Windows)
    public import Cardinal
    public import HTTP
    public import HTTP_Server
    internal import Product_Macro

    extension HTTP.Server.Responder {
        @Memberwise
        public struct Limits: Sendable, Hashable {
            public var head: Duration = .seconds(60)

            public var silence: Duration = .seconds(75)

            public var pause: Duration = .seconds(60)

            public var connections: Cardinal = Cardinal(UInt(4_096))

            public var write: Duration = .seconds(60)

            public var rate: Rate? = Rate()
        }
    }
#endif
