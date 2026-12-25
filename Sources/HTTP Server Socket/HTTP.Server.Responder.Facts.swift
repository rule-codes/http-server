#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9110
    public import Socket

    extension HTTP.Server.Responder {
        public struct Facts: Sendable {
            public let peer: Socket.Address?

            public let local: Socket.Address?

            public let version: IETF.RFC.`9110`.Version

            private let below: any Sendable

            public init(
                peer: Socket.Address? = nil,
                local: Socket.Address? = nil,
                version: IETF.RFC.`9110`.Version,
                below: some Sendable = ()
            ) {
                self.peer = peer
                self.local = local
                self.version = version
                self.below = below
            }
        }
    }

    extension HTTP.Server.Responder.Facts {
        public func below<Value>(as type: Value.Type = Value.self) -> Value? {
            below as? Value
        }
    }
#endif
