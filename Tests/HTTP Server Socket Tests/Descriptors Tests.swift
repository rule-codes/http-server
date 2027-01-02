#if Socket && os(Linux)
    import HTTP_Server_Socket_Test_Support
    import Async_Shutdown
    import Glibc
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import Testing

    @Suite(.bug("https://github.com/rule-codes/toolchain-issues/issues/143"), .bug("https://github.com/rule-codes/toolchain-issues/issues/192")) struct `Descriptors Tests` {
        static func allow(_ descriptors: rlim_t) {
            var allowed = rlimit(rlim_cur: descriptors, rlim_max: descriptors)
            precondition(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &allowed) == 0)
        }

        static func startSanitizerSymbolizer() {
            typealias Symbolize = @convention(c) (UnsafeRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, Int) -> Void
            guard let found = unsafe dlsym(nil, "__sanitizer_symbolize_pc") else { return }
            let symbolize = withUnsafeBytes(of: found) { unsafe $0.load(as: Symbolize.self) }
            var name = [UInt8](repeating: 0, count: 256)
            name.withUnsafeMutableBytes { name in
                "%f".withCString { format in unsafe symbolize(found, format, name.baseAddress!, name.count) }
            }
        }

        static func exhaustible() async throws {
            try await Task.sleep(for: .milliseconds(1))
            startSanitizerSymbolizer()
            allow(256)
        }

        static func soften(to descriptors: rlim_t) -> rlim_t {
            var allowed = rlimit()
            precondition(unsafe getrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &allowed) == 0)
            let former = allowed.rlim_cur
            allowed.rlim_cur = descriptors
            precondition(unsafe setrlimit(__rlimit_resource_t(RLIMIT_NOFILE.rawValue), &allowed) == 0)
            return former
        }

        @Test
        func `a process that may open nothing cannot serve, and the error says why`() async {
            await #expect(processExitsWith: .success) {
                let former = Self.soften(to: 0)
                defer { _ = Self.soften(to: former) }
                let responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("never") })
                let host = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
                do throws(HTTP.Server.Responder.Error) {
                    try await responder.serve(host: host, port: 0)
                    Issue.record("a server listened without a descriptor")
                } catch {
                    guard case .failed(let reason) = error else {
                        Issue.record("expected failed, got \(error)")
                        return
                    }
                    #expect(!reason.isEmpty)
                }
                do throws(HTTP.Server.Responder.Error) {
                    _ = try await responder.bind(host: host, port: 0)
                    Issue.record("a server was bound without a descriptor")
                } catch {
                    guard case .failed(let reason) = error else {
                        Issue.record("expected failed, got \(error)")
                        return
                    }
                    #expect(!reason.isEmpty)
                }
            }
        }

        @Test
        func `a listener that has no descriptor for a client tries again after ten milliseconds`() async {
            await #expect(processExitsWith: .success) {
                let clock = Moved()
                var responder = HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("here") })
                responder.clock = clock
                let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(responder)
                let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
                client.send("GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
                var held: [Int32] = []
                try await Self.exhaustible()
                while case let next = dup(client.descriptor), next >= 0 { held.append(next) }
                let running = Task { await listener.run() }
                await clock.awaits(.milliseconds(10))
                for descriptor in held { HTTP.Server.Client.close(descriptor) }
                await clock.advance(by: .milliseconds(10))
                #expect(await client.read(until: "here").hasPrefix("HTTP/1.1 200"))
                running.cancel()
                await running.value
            }
        }

        @Test
        func `a listener that waits for a descriptor ends when it is cancelled`() async {
            await #expect(processExitsWith: .success) {
                let events = HTTP.Server.Event.Log()
                let clock = Moved()
                var responder = HTTP.Server.Responder(log: events.log, answer: { _ in plain("never") })
                responder.clock = clock
                let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(responder)
                let client = try #require(HTTP.Server.Client(port: Int(listener.port.value)))
                try await Self.exhaustible()
                while dup(client.descriptor) >= 0 {}
                let running = Task { await listener.run() }
                await clock.awaits(.milliseconds(10))
                running.cancel()
                await running.value
                #expect(events.all.last == .stopped)
            }
        }

        @Test
        func `the standard log is silent where standard error is closed`() async {
            await #expect(processExitsWith: .success) {
                HTTP.Server.Client.close(2)
                HTTP.Server.Responder.stderr(.stopped)
            }
        }

        static let openedByTheProcessItself = 3

        static func lowest() -> Int32 {
            let descriptor = dup(0)
            HTTP.Server.Client.close(descriptor)
            return descriptor
        }

        static func isGivenBack(running: Bool) async throws -> Bool {
            let free = lowest()
            let listener = try await `HTTP.Server.Responder.Listener Tests`.bound(HTTP.Server.Responder(log: { _ in }, answer: { _ in plain("never") }))
            if running {
                let running = Task { await listener.run() }
                running.cancel()
                await running.value
            } else {
                await listener.close()
            }
            return lowest() == free
        }

        @Test
        func `a listener has given its descriptor back when its close or its run returns`() async {
            await #expect(processExitsWith: .success) {
                try await Self.exhaustible()
                for running in [true, false] { _ = try await Self.isGivenBack(running: running) }
                var late = 0
                for turn in 0..<200 where !(try await Self.isGivenBack(running: turn.isMultiple(of: 2))) { late += 1 }
                #expect(late <= Self.openedByTheProcessItself)
            }
        }
    }
#endif
