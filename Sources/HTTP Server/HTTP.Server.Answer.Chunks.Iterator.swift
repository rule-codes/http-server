public import Byte
public import HTTP

extension HTTP.Server.Answer.Chunks {
    public struct Iterator {
        let read: () async throws(HTTP.Server.Answer.Chunks.Error) -> [Byte]?
    }
}

extension HTTP.Server.Answer.Chunks.Iterator: AsyncIteratorProtocol {
    public mutating func next() async throws(HTTP.Server.Answer.Chunks.Error) -> [Byte]? {
        try await read()
    }

    public mutating func next(isolation actor: isolated (any Actor)?) async throws(HTTP.Server.Answer.Chunks.Error) -> [Byte]? {
        try await read()
    }
}
