#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import Testing

    extension Allocations {
        @Test
        func `serving a host that is no address is refused after its tasks start`() {
            let responder = HTTP.Server.Responder(limit: { _ in 1 }, answer: { _ in IETF.RFC.`9110`.Message.Response(redirect: "/") })
            Self.record("HTTP.Server.Responder.serve(host:port:)", expected: 25) {
                do {
                    Benchmark.consume(try await responder.serve(host: .registeredName("a"), port: 80))
                } catch {}
            }
        }

        @Test
        func `serving beside other work adds a task group around serving`() {
            let responder = HTTP.Server.Responder(limit: { _ in 1 }, answer: { _ in IETF.RFC.`9110`.Message.Response(redirect: "/") })
            Self.record("HTTP.Server.Responder.serve(host:port:beside:)", expected: 29) {
                do {
                    Benchmark.consume(try await responder.serve(host: .registeredName("a"), port: 80, beside: []))
                } catch {}
            }
        }

    }
#endif
