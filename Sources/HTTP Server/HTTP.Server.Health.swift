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
        await failure() == nil
    }

    public func failure() async -> String? {
        guard probes.count > 1 else {
            guard let probe = probes.first else { return nil }
            return await probe.failure()
        }
        return await withTaskGroup(of: String?.self) { group in
            for probe in probes {
                group.addTask { await probe.failure() }
            }
            while let reason = await group.next() {
                guard let reason else { continue }
                group.cancelAll()
                return reason
            }
            return nil
        }
    }

    public func answer<Content>(_ request: IETF.RFC.`9110`.Message.Request<Content>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        let path = request.target.reference.map { String($0.prefix { $0 != "?" }) }
        guard path == Self.path || path == Self.live else { return nil }
        guard request.method == .get || request.method == .head else {
            return IETF.RFC.`9110`.Message.Response(status: .methodNotAllowed, headers: Self.headers, content: [])
        }
        guard path == Self.path, let reason = await failure() else {
            return IETF.RFC.`9110`.Message.Response(status: .ok, headers: Self.headers, content: [])
        }
        let content = request.method == .head ? [] : [Byte](utf8: reason)
        return IETF.RFC.`9110`.Message.Response(status: .serviceUnavailable, headers: Self.headers, content: content)
    }

    static let headers: IETF.RFC.`9110`.Message.Headers = [
        IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store")),
        IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Robots-Tag"), value: IETF.RFC.`9110`.Field.Value(unchecked: "noindex")),
    ]
}

extension HTTP.Server.Probe {
    func failure() async -> String? {
        do {
            return try await ContinuousClock().within(deadline) { () async throws(CancellationError) in
                let reason = await examine()
                if Task.isCancelled { throw CancellationError() }
                return reason
            }
        } catch {
            return "a probe did not answer in \(deadline)"
        }
    }
}
