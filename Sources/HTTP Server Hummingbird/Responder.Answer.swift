#if Hummingbird
    public import Byte
    public import RFC_9110

    extension Responder {
        public typealias Chunks = any AsyncSequence<[Byte], Never> & Sendable

        public enum Answer: Sendable {
            case whole(IETF.RFC.`9110`.Message.Response<[Byte]>)
            case streamed(IETF.RFC.`9110`.Message.Response<Chunks>)
        }
    }
#endif
