#if Socket && os(Linux)
    import HTTP_Server_Socket_Test_Support
    import Glibc
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import Testing

    @Suite(.enabled(if: unsafe getenv("HTTP_GARDEN") != nil), .bug("https://github.com/rule-codes/Issues/issues/435")) struct `HTTP Garden Tests` {
        @Test
        func `each input of the Garden is read as the reference servers read it, but for the reviewed differences`() async throws {
            let path = try #require(unsafe getenv("HTTP_GARDEN").map { unsafe String(cString: $0) })
            let trophies = try #require(Garden.contents(of: path + "/TROPHIES.md"))
            let inputs = Garden.inputs(in: trophies)
            #expect(inputs.count >= 70)
            let events = Events()
            let responder = HTTP.Server.Responder(log: { events.log($0) }, answer: { Garden.answer($0) })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            var reviewed = Dictionary(uniqueKeysWithValues: Garden.differences.map { ($0.input, $0) })
            var differences = 0
            for input in inputs {
                let payload = Garden.unescaped(input)
                async let ours = Self.exchange(payload, port: port)
                let read = await withTaskGroup(of: (Int, [Garden.Outcome]?).self) { group in
                    for (index, reference) in Garden.ports.enumerated() {
                        group.addTask { (index, await Self.exchange(payload, port: reference.port)) }
                    }
                    var read = [[Garden.Outcome]?](repeating: nil, count: Garden.ports.count)
                    for await (index, outcomes) in group { read[index] = outcomes }
                    return read
                }
                let our = try #require(await ours)
                var differing: [String] = []
                var shown = ["ours: \(our)"]
                for (reference, outcomes) in zip(Garden.ports, read) {
                    let theirs = try #require(outcomes, "\(reference.name) takes no connection")
                    #expect(!theirs.contains(.failed), "\(reference.name) failed on \(input)")
                    if theirs != our { differing.append(reference.name) }
                    shown.append("\(reference.name): \(theirs)")
                }
                let listed = reviewed.removeValue(forKey: input)
                if !differing.isEmpty { differences += 1 }
                if differing != listed?.references ?? [] {
                    Issue.record("\(input) differs from \(differing), listed \(listed?.references ?? [])\n\(shown.joined(separator: "\n"))")
                }
            }
            #expect(reviewed.keys.sorted() == [], "listed, and no input of the Garden")
            print("HTTP Garden: inputs \(inputs.count), differences \(differences), listed \(Garden.differences.count)")
        }

        static func exchange(_ payload: [UInt8], port: Int) async -> [Garden.Outcome]? {
            guard let client = Client(port: port) else { return nil }
            defer { client.close() }
            var sent = 0
            while sent < payload.count {
                let count = payload[sent...].withUnsafeBytes { unsafe send(client.descriptor, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
                guard count > 0 else { break }
                sent += count
            }
            var received: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 4096)
            let clock = ContinuousClock()
            var latest = clock.now
            while clock.now - latest < .seconds(1) {
                let count = buffer.withUnsafeMutableBytes { unsafe recv(client.descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                if count > 0 {
                    received += buffer[..<count]
                    latest = clock.now
                } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK) {
                    break
                } else {
                    do {
                        try await clock.sleep(for: .milliseconds(10))
                    } catch {
                        break
                    }
                }
            }
            return Garden.outcomes(of: received[...])
        }
    }
#endif
