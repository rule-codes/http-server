public import HTTP

extension HTTP.Server {
    /// One check of a server's readiness, with the time it is given.
    public struct Probe: Sendable {
        public let deadline: Duration

        public let check: @Sendable () async -> Bool

        public init(deadline: Duration = Probe.deadline, check: @escaping @Sendable () async -> Bool) {
            self.deadline = deadline
            self.check = check
        }
    }
}

extension HTTP.Server.Probe {
    public static let deadline: Duration = .seconds(5)
}
