public import HTTP

extension HTTP.Server.Body {
    public enum Error: Swift.Error, Swift.Hashable, Sendable {
        case tooLong(limit: Int)
        case broken
        case cancelled
        case closed
    }
}
