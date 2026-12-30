public import Async_Sequence
public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server.Answer {
    public struct Chunks: Sendable {
        public var fields: Fields

        var source: Async.Sequence.Witness<[Byte], HTTP.Server.Answer.Chunks.Error>

        let ending: @Sendable () -> IETF.RFC.`9110`.Message.Trailers?

        public init<Source: AsyncSequence & Sendable>(
            _ source: Source,
            adding fields: Fields = .all,
            trailers: @escaping @Sendable () -> IETF.RFC.`9110`.Message.Trailers? = { nil }
        ) where Source.Element == [Byte] {
            self.fields = fields
            self.ending = trailers
            self.source = Async.Sequence.Witness(source, transform: { _ in .cut })
        }
    }
}

extension HTTP.Server.Answer.Chunks {
    public var trailers: IETF.RFC.`9110`.Message.Trailers? { ending() }
}

extension HTTP.Server.Answer.Chunks: AsyncSequence {
    public func makeAsyncIterator() -> Async.Sequence.Witness<[Byte], HTTP.Server.Answer.Chunks.Error>.Iterator {
        source.makeAsyncIterator()
    }
}

extension HTTP.Server.Answer.Chunks {
    public func holding(_ place: HTTP.Server.Room.Place) -> Self {
        var held = self
        held.source = Async.Sequence.Witness { [source] in
            _ = place
            return source.makeAsyncIterator()
        }
        return held
    }
}
