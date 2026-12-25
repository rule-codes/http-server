#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import HTTP_Server
    import HTTP_Server_Command
    import Testing

    extension Allocations {
        @Test
        func `the schema of an address builds its two options`() {
            Self.record("HTTP.Server.Address.schema", expected: 12) {
                Benchmark.consume(HTTP.Server.Address.schema)
            }
        }

    }
#endif
