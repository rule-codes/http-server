public import HTTP

extension HTTP.Server.Body {
    public enum Error: Swift.Error, Swift.Hashable {
        case tooLong(limit: Int)
        case broken
        case cancelled
        case closed
    }
}
