public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public enum Answer: Sendable {
        case whole(IETF.RFC.`9110`.Message.Response<[Byte]>)
        case streamed(IETF.RFC.`9110`.Message.Response<Chunks>)
    }
}
