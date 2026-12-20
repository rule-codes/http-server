public import Byte
import Clock_Concurrency
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Health: Sendable {
        public let probes: [Probe]

        public init(_ probes: [Probe]) {
            self.probes = probes
        }
    }
}

extension HTTP.Server.Health {
    public static let path = "/health"

    public static let live = "/health/live"

    public func ready() async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for probe in probes {
                group.addTask {
                    do {
                        return try await ContinuousClock().within(probe.deadline) { () async throws(CancellationError) in
                            let passed = await probe.check()
                            if Task.isCancelled { throw CancellationError() }
                            return passed
                        }
                    } catch {
                        return false
                    }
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
