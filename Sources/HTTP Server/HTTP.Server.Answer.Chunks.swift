public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server.Answer {
    public struct Chunks: Sendable {
        public var fields: Fields

        var start: @Sendable () -> () async throws(HTTP.Server.Answer.Chunks.Error) -> [Byte]?

        let ending: @Sendable () -> IETF.RFC.`9110`.Message.Trailers?

        public init<Source: AsyncSequence & Sendable>(
            _ source: Source,
            adding fields: Fields = .all,
            trailers: @escaping @Sendable () -> IETF.RFC.`9110`.Message.Trailers? = { nil }
        ) where Source.Element == [Byte] {
            self.fields = fields
            self.ending = trailers
            self.start = {
                var iterator = source.makeAsyncIterator()
                return { () async throws(HTTP.Server.Answer.Chunks.Error) -> [Byte]? in
                    do {
                        return try await iterator.next(isolation: #isolation)
                    } catch {
                        throw .cut
                    }
                }
            }
        }
    }
}

extension HTTP.Server.Answer.Chunks {
    public var trailers: IETF.RFC.`9110`.Message.Trailers? { ending() }
}

extension HTTP.Server.Answer.Chunks: AsyncSequence {
    public typealias Element = [Byte]

    public typealias Failure = HTTP.Server.Answer.Chunks.Error

    public func makeAsyncIterator() -> Iterator { Iterator(read: start()) }
}

extension HTTP.Server.Answer.Chunks {
    public func holding(_ place: HTTP.Server.Room.Place) -> Self {
        var held = self
        held.start = { [start] in
            _ = place
            return start()
        }
        return held
    }
}
