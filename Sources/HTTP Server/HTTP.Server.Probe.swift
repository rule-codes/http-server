public import HTTP

extension HTTP.Server {
    public struct Probe: Sendable {
        public let deadline: Duration

        public let examine: @Sendable () async -> String?

        public init(deadline: Duration = Probe.deadline, examine: @escaping @Sendable () async -> String?) {
            self.deadline = deadline
            self.examine = examine
        }

        public init(deadline: Duration = Probe.deadline, check: @escaping @Sendable () async -> Bool) {
            self.init(deadline: deadline) { await check() ? nil : "a probe failed" }
        }
    }
}

extension HTTP.Server.Probe {
    public static let deadline: Duration = .seconds(5)
}
