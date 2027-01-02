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

    @Suite(.enabled(if: unsafe getenv("SLOWHTTPTEST") != nil), .hang, .bug("https://github.com/rule-codes/Issues/issues/435")) struct `slowhttptest Tests` {
        @Test(arguments: Mode.all)
        func `a mode of slowhttptest leaves a second client answered and each of its connections closed within the limit`(
            _ mode: Mode
        ) async throws {
            let server = Process.Spawn.Configuration(executable: try #require(HTTP.Server.Child.helper(named: "_Slow Test Process")), stdout: .pipe)
            _ = try await Process.Spawn.running(server) { child throws in
                var output = child.output.take()!
                var said = ""
                try await HTTP.Server.Child.read(&output, into: &said, until: "\n")
                let port = try #require(said.split(separator: "\n").first.flatMap { Int($0.dropFirst("port ".count)) })
                let attack = Process.Spawn.Configuration(
                    executable: try #require(Self.tool),
                    arguments: mode.arguments + ["-c", "50", "-r", "50", "-l", "90", "-u", "http://127.0.0.1:\(port)\(mode.path)"],
                    stdout: .null
                )
                async let attacked = Process.Spawn.running(attack) { tool throws in try await tool.exited() }
                let connections = try await Self.watch(port: port, for: .seconds(mode.limit + 15))
                let status = try await attacked.status
                #expect(status == .exited(code: 0))
                #expect(connections.count >= 50)
                #expect(connections.values.allSatisfy { !$0.isOpen })
                let longest = connections.values.map(\.held).max() ?? .zero
                #expect(longest <= .seconds(mode.limit + 10))
                if mode.stalls { #expect(longest >= .seconds(mode.limit - 10)) }
                print("slowhttptest \(mode.testDescription): \(connections.count) connections, the longest held \(longest)")
                try child.control.signal(.kill)
                await output.close()
            }
        }

        @Test func `the watcher does not take a second client for a connection of the attack that had the same port`() async throws {
            let server = Process.Spawn.Configuration(executable: try #require(HTTP.Server.Child.helper(named: "_Slow Test Process")), stdout: .pipe)
            _ = try await Process.Spawn.running(server) { child throws in
                var output = child.output.take()!
                var said = ""
                try await HTTP.Server.Child.read(&output, into: &said, until: "\n")
                let port = try #require(said.split(separator: "\n").first.flatMap { Int($0.dropFirst("port ".count)) })
                let first = try #require(HTTP.Server.Client(port: port))
                let used = first.local
                first.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
                #expect(await first.ended())
                first.close()
                let second = try #require(HTTP.Server.Client(port: port, from: (Self.second, used)))
                second.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
                #expect(await second.read(until: "here").hasPrefix("HTTP/1.1 200"))
                #expect(Self.sockets(port: port)[used] == false)
                second.close()
                try child.control.signal(.kill)
                await output.close()
            }
        }

        struct Span {
            let first: ContinuousClock.Instant

            var last: ContinuousClock.Instant

            var isOpen: Bool

            var held: Duration { last - first }
        }

        static func watch(port: Int, for window: Duration) async throws -> [Int: Span] {
            let clock = ContinuousClock()
            let started = clock.now
            var seen: [Int: Span] = [:]
            var asked = started
            while clock.now - started < window {
                let table = sockets(port: port)
                let now = clock.now
                for (peer, isOpen) in table {
                    if isOpen { seen[peer, default: Span(first: now, last: now, isOpen: true)].last = now }
                    if !isOpen, seen[peer] == nil { seen[peer] = Span(first: now, last: now, isOpen: false) }
                }
                for peer in seen.keys { seen[peer]?.isOpen = table[peer] == true }
                if now >= asked {
                    let second = try #require(HTTP.Server.Client(port: port, from: (Self.second, 0)))
                    second.send("GET / HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
                    let answer = await second.read(until: "here")
                    second.close()
                    #expect(answer.hasPrefix("HTTP/1.1 200"))
                    #expect(clock.now - now < .seconds(5))
                    asked = now.advanced(by: .seconds(1))
                }
                try await clock.sleep(for: .milliseconds(200))
            }
            return seen
        }
    }

    extension `slowhttptest Tests` {
        static let second = "127.0.0.2"

        struct Mode: Sendable, CustomTestStringConvertible {
            let testDescription: String

            let arguments: [String]

            let path: String

            let limit: Int

            let stalls: Bool

            static let all = [
                Mode(testDescription: "slow head", arguments: ["-H", "-i", "10"], path: "/", limit: 60, stalls: true),
                Mode(testDescription: "slow body", arguments: ["-B", "-i", "10", "-s", "8192"], path: "/", limit: 20, stalls: true),
                Mode(testDescription: "slow read", arguments: ["-X", "-n", "70", "-z", "32", "-w", "512", "-y", "1024"], path: "/large", limit: 60, stalls: true),
                Mode(testDescription: "ranges", arguments: ["-R"], path: "/", limit: 75, stalls: false),
            ]
        }

        static var tool: String? {
            unsafe getenv("SLOWHTTPTEST").map { unsafe String(cString: $0) }
        }

        static func sockets(port: Int) -> [Int: Bool] {
            guard let table = unsafe fopen("/proc/net/tcp", "r") else { return [:] }
            defer { _ = unsafe fclose(table) }
            var peers: [Int: Bool] = [:]
            var line = [CChar](repeating: 0, count: 512)
            while line.withUnsafeMutableBufferPointer({ unsafe fgets($0.baseAddress, 512, table) != nil }) {
                let fields = String(decoding: line.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    .split(separator: " ")
                guard fields.count > 3, fields[3] != "0A",
                    fields[1].split(separator: ":").last.flatMap({ Int($0, radix: 16) }) == port,
                    fields[2].hasPrefix("0100007F:"),
                    let peer = fields[2].split(separator: ":").last.flatMap({ Int($0, radix: 16) })
                else { continue }
                peers[peer] = fields[3] == "01" || fields[3] == "08"
            }
            return peers
        }
    }
#endif
