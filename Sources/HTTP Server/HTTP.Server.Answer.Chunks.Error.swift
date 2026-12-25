public import HTTP

extension HTTP.Server.Answer.Chunks {
    public enum Error: Swift.Error, Swift.Hashable, Sendable {
        case cut
    }
}
