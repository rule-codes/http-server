#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder.Multiplexing {
        public enum Preface: Swift.Hashable, Sendable {
            case refused
            case accepted
        }
    }
#endif
