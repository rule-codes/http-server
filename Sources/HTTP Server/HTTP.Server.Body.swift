public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Body: Sendable {
        let read: @Sendable () async throws(Error) -> [Byte]?

        let ending: @Sendable () -> IETF.RFC.`9110`.Message.Trailers?

        public init(
            trailers: @escaping @Sendable () -> IETF.RFC.`9110`.Message.Trailers? = { nil },
            next: @escaping @Sendable () async throws(Error) -> [Byte]?
        ) {
            self.read = next
            self.ending = trailers
        }
    }
}

extension HTTP.Server.Body {
    public var trailers: IETF.RFC.`9110`.Message.Trailers? { ending() }
}

extension HTTP.Server.Body: AsyncSequence {
    public typealias Element = [Byte]

    public typealias Failure = HTTP.Server.Body.Error

    public func makeAsyncIterator() -> Iterator { Iterator(body: self) }
}
