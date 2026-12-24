#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9110

    extension HTTP.Server.Responder.Switch {
        public enum Refusal: Swift.Error, Swift.Hashable, Sendable {
            case notOffered(protocol: String)
            case notConnect(method: IETF.RFC.`9110`.Method)
        }
    }
#endif
