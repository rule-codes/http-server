public import Byte
public import HTTP
public import IETF_RFC_9110

extension IETF.RFC.`9110`.Message.Response where Content == HTTP.Server.Answer.Chunks {
    @_disfavoredOverload
    public init<Source: AsyncSequence & Sendable>(
        status: IETF.RFC.`9110`.Status,
        reason: IETF.RFC.`9110`.Status.Reason? = nil,
        headers: IETF.RFC.`9110`.Message.Headers = [],
        content: Source?,
        trailers: IETF.RFC.`9110`.Message.Trailers = []
    ) where Source.Element == [Byte] {
        let chunks: HTTP.Server.Answer.Chunks? = content.map { HTTP.Server.Answer.Chunks($0) }
        self.init(status: status, reason: reason, headers: headers, content: chunks, trailers: trailers)
    }
}
