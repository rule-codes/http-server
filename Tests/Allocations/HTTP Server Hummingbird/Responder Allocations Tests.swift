#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import HTTP_Server
    import HTTP_Server_Hummingbird
    import Hummingbird
    import IETF_RFC_9110
    import Testing

    extension Allocations {
        @Test
        func `a responder of whole responses keeps the closure that wraps its answer`() {
            Self.record(
                "HTTP.Server.Responder.init(limit: (IETF.RFC.`9110`.MediaType?) -> Int, deadline: Duration, log: (Event) -> Void, answer: (IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]>)",
                expected: 1
            ) {
                Benchmark.consume(HTTP.Server.Responder(limit: { _ in 1 }, answer: { _ in IETF.RFC.`9110`.Message.Response(redirect: "/") }))
            }
        }

        @Test
        func `a Hummingbird response keeps its header fields and its body buffer`() {
            let response = IETF.RFC.`9110`.Message.Response(text: "a")
            Self.record("Response.init(_:)", expected: 4) {
                Benchmark.consume(Response(response))
            }
        }
    }
#endif
