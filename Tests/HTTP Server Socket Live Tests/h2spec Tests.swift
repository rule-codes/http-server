#if Socket && os(Linux)
    import HTTP_Server_Socket_Test_Support
    import Glibc
    import HTTP
    import HTTP_Server
    import Process
    import Stream
    import Stream_Test_Support
    import Thread_Event_Stream
    import Testing

    @Suite(.enabled(if: unsafe getenv("H2SPEC") != nil)) struct `h2spec Tests` {
        static let apart: Set<String> = [
            "2: Sends invalid connection preface",
            "1: Sends HEADERS frame that depends on itself",
            "2: Sends PRIORITY frame that depend on itself",
        ]

        @Test
        func `h2spec finds only what a port that also speaks HTTP1 answers itself, and the priorities that RFC 9113 dropped`() async throws {
            let server = Process.Spawn.Configuration(
                executable: try #require(HTTP.Server.Child.helper(named: "_Serve Test Process")),
                arguments: ["multiplex"],
                stdout: .pipe
            )
            _ = try await Process.Spawn.running(server) { child throws in
                var output = child.output.take()!
                var said = ""
                try await HTTP.Server.Child.read(&output, into: &said, until: "\n")
                let port = try #require(said.split(separator: "\n").first.flatMap { Int($0.dropFirst("port ".count)) })
                let tool = Process.Spawn.Configuration(
                    executable: try #require(unsafe getenv("H2SPEC").map { unsafe String(cString: $0) }),
                    arguments: ["-h", "127.0.0.1", "-p", "\(port)", "-o", "2"],
                    stdout: .pipe
                )
                var found = ""
                _ = try await Process.Spawn.running(tool) { tool throws in
                    var output = tool.output.take()!
                    try await HTTP.Server.Child.read(&output, into: &found, until: " failed\n")
                    try await tool.exited()
                    await output.close()
                }
                let failures = found.split(separator: "\n").compactMap { line in
                    line.split(separator: "× ", maxSplits: 1).count == 2 || line.contains("× ") ? line.split(separator: "× ").last.map(String.init) : nil
                }
                #expect(found.contains("146 tests"))
                #expect(Self.apart.isSuperset(of: failures))
                try child.control.signal(.kill)
                await output.close()
            }
        }
    }
#endif
