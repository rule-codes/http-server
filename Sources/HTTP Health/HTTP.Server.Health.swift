import Async_Deadline
public import Byte
public import HTTP
public import HTTP_Server
public import RFC_9110

extension HTTP.Server {
    public struct Health: Sendable {
        public let probes: [Probe]

        public init(_ probes: [Probe]) {
            self.probes = probes
        }
    }
}

extension HTTP.Server.Health {
    public struct Probe: Sendable {
        public let deadline: Duration

        public let check: @Sendable () async -> Bool

        public init(deadline: Duration = Probe.deadline, check: @escaping @Sendable () async -> Bool) {
            self.deadline = deadline
            self.check = check
        }

        public static let deadline: Duration = .seconds(5)
    }
}

extension HTTP.Server.Health {
    public static let path = "/health"

    public static let live = "/health/live"

    public func ready() async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for probe in probes {
                group.addTask {
                    await Async.Deadline.value(within: probe.deadline, otherwise: false, of: probe.check)
                }
            }
            while let passed = await group.next() {
                guard passed else {
                    group.cancelAll()
                    return false
                }
            }
            return true
        }
    }

    public func answer<Content>(_ request: IETF.RFC.`9110`.Message.Request<Content>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        let path = request.target.reference.map { String($0.prefix { $0 != "?" }) }
        guard path == Self.path || path == Self.live else { return nil }
        guard request.method == .get || request.method == .head else {
            return IETF.RFC.`9110`.Message.Response(status: .methodNotAllowed, headers: Self.headers, content: [])
        }
        let passed = path == Self.live ? true : await ready()
        return IETF.RFC.`9110`.Message.Response(status: passed ? .ok : .serviceUnavailable, headers: Self.headers, content: [])
    }

    static let headers: IETF.RFC.`9110`.Message.Headers = [
        IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store")),
        IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Robots-Tag"), value: IETF.RFC.`9110`.Field.Value(unchecked: "noindex")),
    ]
}
