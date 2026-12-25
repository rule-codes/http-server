public import Byte
public import HTTP

extension HTTP.Server.Body {
    public struct Iterator {
        let body: HTTP.Server.Body
    }
}

extension HTTP.Server.Body.Iterator: AsyncIteratorProtocol {
    public mutating func next() async throws(HTTP.Server.Body.Error) -> [Byte]? {
        try await body.read()
    }

    public mutating func next(isolation actor: isolated (any Actor)?) async throws(HTTP.Server.Body.Error) -> [Byte]? {
        try await body.read()
    }
}

@available(*, unavailable, message: "An iterator reads in the task that made it; send its body instead.")
extension HTTP.Server.Body.Iterator: Sendable {}
