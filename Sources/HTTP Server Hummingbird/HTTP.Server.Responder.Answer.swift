#if Hummingbird
    public import Byte
    public import HTTP
    public import HTTP_Server
    public import RFC_9110

    extension HTTP.Server.Responder {
        public typealias Chunks = any AsyncSequence<[Byte], Never> & Sendable

        public enum Answer: Sendable {
            case whole(IETF.RFC.`9110`.Message.Response<[Byte]>)
            case streamed(IETF.RFC.`9110`.Message.Response<Chunks>)
        }
    }
#endif
