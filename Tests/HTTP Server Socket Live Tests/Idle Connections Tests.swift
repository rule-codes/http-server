#if Socket && os(Linux)
    import HTTP_Server_Socket_Test_Support
    import Glibc
    import HTTP
    import HTTP_Server
    import Process
    import Stream
    import Stream_Test_Support
    import Thread_Event_Stream
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite(.enabled(if: unsafe getenv("IDLE_SERVER") != nil), .hang) struct `Idle Connections Tests` {
        static let connections = 10_000

        static let bound = 84 * 1024

        @Test
        func `ten thousand idle connections each hold no more resident memory than the bound`() async throws {
            let descriptors = Self.connections + 100
            var allowed = rlimit()
            try #require(unsafe getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &allowed) == 0)
            guard allowed.rlim_max >= descriptors else {
                try Test.cancel("could not be measured: \(allowed.rlim_max) open files are allowed and \(descriptors) are needed")
            }
            allowed.rlim_cur = allowed.rlim_max
            try #require(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &allowed) == 0)

            let server = Process.Spawn.Configuration(
                executable: try #require(unsafe getenv("IDLE_SERVER").map { unsafe String(cString: $0) }),
                arguments: ["idle"],
                stdout: .pipe
            )
            _ = try await Process.Spawn.running(server) { child throws in
                var output = child.output.take()!
                var said = ""
                try await HTTP.Server.Child.read(&output, into: &said, until: "\n")
                let words = said.split(whereSeparator: { $0 == " " || $0 == "\n" })
                try #require(words.count == 4)
                let process = try #require(Int(words[1]))
                let port = try #require(Int(words[3]))

                let warm = try #require(await Self.answered(port: port))
                warm.close()
                let before = try #require(Self.resident(of: process))

                var idle: [HTTP.Server.Client] = []
                defer { for client in idle { client.close() } }
                for _ in 0..<Self.connections {
                    let client = try #require(HTTP.Server.Client(port: port))
                    idle.append(client)
                    client.send(Self.request)
                }
                for client in idle {
                    try #require(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
                }
                let after = try #require(Self.resident(of: process))

                for client in [idle[0], idle[Self.connections - 1]] {
                    client.send(Self.request)
                    #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
                }
                let each = (after - before) / Self.connections
                print("idle connections: \(each) bytes per connection, bound \(Self.bound), resident \(before) before and \(after) with \(Self.connections)")
                #expect(each > 0)
                #expect(each <= Self.bound)
                try child.control.signal(.kill)
                await output.close()
            }
        }
    }

    extension `Idle Connections Tests` {
        static let request = "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n"

        static func answered(port: Int) async -> HTTP.Server.Client? {
            guard let client = HTTP.Server.Client(port: port) else { return nil }
            client.send(request)
            guard await client.read(until: "here").hasPrefix("HTTP/1.1 200") else {
                client.close()
                return nil
            }
            return client
        }

        static func resident(of process: Int) -> Int? {
            guard let file = unsafe fopen("/proc/\(process)/status", "r") else { return nil }
            defer { unsafe fclose(file) }
            var line = [CChar](repeating: 0, count: 256)
            while unsafe fgets(&line, Int32(line.count), file) != nil {
                let text = String(decoding: line.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                guard text.hasPrefix("VmRSS:") else { continue }
                return text.split(whereSeparator: \.isWhitespace).dropFirst().first.flatMap { Int($0) }.map { $0 * 1024 }
            }
            return nil
        }
    }
#endif
