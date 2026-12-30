public import Byte
public import Either
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public enum Answer: Sendable {
        case whole(IETF.RFC.`9110`.Message.Response<[Byte]>)
        case streamed(IETF.RFC.`9110`.Message.Response<Chunks>)
    }
}

extension HTTP.Server.Answer {
    public init<Source: AsyncSequence & Sendable>(
        _ answer: Either<IETF.RFC.`9110`.Message.Response<[Byte]>, IETF.RFC.`9110`.Message.Response<Source>>
    ) where Source.Element == [Byte] {
        switch answer {
        case .left(let whole):
            self = .whole(whole)

        case .right(let streamed):
            self = .streamed(
                .init(
                    status: streamed.status,
                    reason: streamed.reason,
                    headers: streamed.headers,
                    content: streamed.content.map { source in Chunks(source) },
                    trailers: streamed.trailers
                )
            )
        }
    }
}
