#if Hummingbird
    public import Byte
    public import HTTP
    public import HTTP_Server
    public import RFC_9110

    extension HTTP.Server {
        /// What a responder's function gives back: a whole response, or a head whose body is written chunk by chunk.
        public enum Answer: Sendable {
            case whole(IETF.RFC.`9110`.Message.Response<[Byte]>)
            case streamed(IETF.RFC.`9110`.Message.Response<Chunks>)
        }
    }

    extension HTTP.Server.Answer {
        public typealias Chunks = any AsyncSequence<[Byte], Never> & Sendable
    }
#endif
