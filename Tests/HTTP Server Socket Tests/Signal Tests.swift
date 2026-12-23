#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import Process
    import Testing

    @Suite struct `Signal Tests` {
        @Test(arguments: [ISO.`9945`.Kernel.Signal.Number.terminate, .interrupt])
        func `a server that gets SIGTERM or SIGINT answers the open exchange and exits with 0`(
            _ signal: ISO.`9945`.Kernel.Signal.Number
        ) async throws {
            let child = try Process.Spawn.reading(
                Process.Spawn.Configuration(executable: try #require(Self.helper), stdout: .pipe)
            )
            var said = ""
            try Self.read(child, into: &said, until: "\n")
            let port = try #require(said.split(separator: "\n").first.flatMap { Int($0.dropFirst("port ".count)) })
            let socket = try #require(Client(port: port))
            socket.send("GET /open HTTP/1.1\r\nHost: localhost\r\n\r\n")
            try Self.read(child, into: &said, until: "open\n")
            try Kernel.Process.Kill.kill(child.id, signal)
            let answer = await socket.read(until: "whole answer")
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.hasSuffix("whole answer"))
            #expect(await socket.ended(within: .seconds(5)))
            socket.close()
            try Self.read(child, into: &said, until: "stopped\n")
            #expect(said == "port \(port)\nopen\nstopped\n")
            #expect(try child.wait() == .exited(code: 0))
        }
    }

    extension `Signal Tests` {
        static var image: String {
            #if canImport(Darwin)
                var image = unsafe Dl_info()
                if unsafe dladdr(#dsohandle, &image) != 0, let name = unsafe image.dli_fname { return unsafe String(cString: name) }
            #endif
            return CommandLine.arguments[0]
        }

        static var helper: String? {
            var folder = image.split(separator: "/", omittingEmptySubsequences: false).dropLast()
            while !folder.isEmpty {
                let path = (folder + ["_Serve Test Process"]).joined(separator: "/")
                if unsafe access(path, X_OK) == 0 { return path }
                folder = folder.dropLast()
            }
            return nil
        }

        static func read(_ child: Process.Reader, into said: inout String, until marker: String) throws(Process.Error) {
            while !said.hasSuffix(marker) {
                let bytes = try child.read(upTo: 4096)
                guard !bytes.isEmpty else { return }
                said += String(decoding: bytes, as: UTF8.self)
            }
        }
    }
#endif
