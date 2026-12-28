#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import Byte
    import Process
    import Stream
    import Stream_Test_Support
    import Thread_Event_Stream
    import Testing

    @Suite struct `Signal Tests` {
        @Test(arguments: [ISO.`9945`.Kernel.Signal.Number.terminate, .interrupt])
        func `a server that gets SIGTERM or SIGINT, once or twice, answers the open exchange and exits with 0`(
            _ signal: ISO.`9945`.Kernel.Signal.Number
        ) async throws {
            let configuration = Process.Spawn.Configuration(executable: try #require(Self.helper(named: "_Serve Test Process")), stdout: .pipe)
            let finished = try await Process.Spawn.running(configuration) { child throws in
                var output = child.output.take()!
                var said = ""
                try await Self.read(&output, into: &said, until: "\n")
                let port = try #require(said.split(separator: "\n").first.flatMap { Int($0.dropFirst("port ".count)) })
                let socket = try #require(Client(port: port))
                socket.send("GET /open HTTP/1.1\r\nHost: localhost\r\n\r\n")
                try await Self.read(&output, into: &said, until: "open\n")
                try child.control.signal(signal)
                try await Self.read(&output, into: &said, until: "told\n")
                try child.control.signal(signal)
                let answer = await socket.read(until: "whole answer")
                #expect(answer.hasPrefix("HTTP/1.1 200"))
                #expect(answer.hasSuffix("whole answer"))
                #expect(await socket.ended(within: .seconds(5)))
                socket.close()
                try await Self.read(&output, into: &said, until: "stopped\n")
                #expect(said == "port \(port)\nopen\ntold\nstopped\n")
                try await child.exited()
                await output.close()
            }
            #expect(finished.status == .exited(code: 0))
        }

        @Test
        func `a listener leaves the signals of its process alone`() async throws {
            let configuration = Process.Spawn.Configuration(executable: try #require(Self.helper(named: "_Serve Test Process")), arguments: ["run"], stdout: .pipe)
            let finished = try await Process.Spawn.running(configuration) { child throws in
                var output = child.output.take()!
                var said = ""
                try await Self.read(&output, into: &said, until: "\n")
                #expect(said.hasPrefix("port "))
                try child.control.signal(.terminate)
                try await child.exited()
                await output.close()
            }
            #expect(finished.status == .signaled(signal: ISO.`9945`.Kernel.Signal.Number.terminate.rawValue))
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

        static func helper(named name: String) -> String? {
            var folder = image.split(separator: "/", omittingEmptySubsequences: false).dropLast()
            while !folder.isEmpty {
                let path = (folder + [Substring(name)]).joined(separator: "/")
                if unsafe access(path, X_OK) == 0 { return path }
                folder = folder.dropLast()
            }
            return nil
        }

        static func read(_ output: inout Kernel.Descriptor.Reader, into said: inout String, until marker: String) async throws {
            while !said.hasSuffix(marker) {
                let next = try await Stream.Laws.read(once: &output, maximum: 4096)
                said += String(decoding: next.bytes.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                guard !next.ended else { return }
            }
        }
    }
#endif
