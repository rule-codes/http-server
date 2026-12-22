#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import HTTP_Server
    import IETF_RFC_3986
    import Testing

    extension Allocations {
        static let origin = IETF.RFC.`3986`.URI(scheme: .http, authority: IETF.RFC.`3986`.URI.Authority(host: .registeredName("a")), path: ["a"])

        @Test
        func `a canonical origin keeps the set of hosts it moves`() {
            Self.record("HTTP.Server.Canonical.init(origin:aliases:)", expected: 1) {
                Benchmark.consume(HTTP.Server.Canonical(origin: Self.origin))
            }
        }

        @Test
        func `a probe of a check keeps the closure that wraps it`() {
            Self.record("HTTP.Server.Probe.init(deadline:check:)", expected: 1) {
                Benchmark.consume(HTTP.Server.Probe(check: { true }))
            }
        }
    }
#endif
