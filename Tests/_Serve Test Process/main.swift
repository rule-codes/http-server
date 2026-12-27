#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import ISO_9945_Kernel_Terminal
    import Kernel
    import Kernel_Signal
    import Terminal

    @Sendable func say(_ line: String) {
        do throws(ISO.`9945`.Kernel.IO.Write.Error) {
            try Terminal.Stream.stdout.write([Byte](utf8: "\(line)\n"))
        } catch {}
    }

    let responder = HTTP.Server.Responder(
        limit: { _ in 64 },
        log: { event in
            switch event {
            case .started(_, let port): say("port \(port)")
            case .stopped: say("stopped")
            default: break
            }
        },
        answer: { _ -> IETF.RFC.`9110`.Message.Response<[Byte]> in
            let signal = Task.immediate { try await Kernel.Signal.Termination.wait() }
            say("open")
            do {
                _ = try await signal.value
                try await ContinuousClock().sleep(for: .milliseconds(200))
            } catch {
                return IETF.RFC.`9110`.Message.Response(status: .internalServerError)
            }
            return IETF.RFC.`9110`.Message.Response(status: .ok, content: [Byte](utf8: "whole answer"))
        }
    )

    @Sendable func content(_ body: HTTP.Server.Body?) async -> [Byte] {
        var content: [Byte] = []
        do {
            if let body { for try await piece in body { content += piece } }
        } catch {
            return [Byte](utf8: "\(error)")
        }
        return content
    }

    @Sendable func chunks() -> AsyncStream<[Byte]> {
        AsyncStream { feed in
            for piece in ["one ", "two ", "three"] { feed.yield([Byte](utf8: piece)) }
            feed.finish()
        }
    }

    func multiplexing() -> HTTP.Server.Responder {
        let large = [Byte](repeating: Byte(bitPattern: 97), count: 4 * 1024 * 1024)
        var responder = HTTP.Server.Responder(
            limit: { _ in 16 * 1024 * 1024 },
            log: { event in if case .started(_, let port) = event { say("port \(port)") } },
            arriving: { request in
                let content = await content(request.content)
                return switch request.target.reference {
                case "/large": .whole(IETF.RFC.`9110`.Message.Response(status: .ok, content: large))
                case "/echo": .whole(IETF.RFC.`9110`.Message.Response(status: .ok, content: content))
                case "/stream": .streamed(IETF.RFC.`9110`.Message.Response(status: .ok, content: chunks()))
                default: .whole(IETF.RFC.`9110`.Message.Response(status: .ok, content: [Byte](utf8: "here")))
                }
            }
        )
        responder.multiplexing.preface = .accepted
        return responder
    }

    let host = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
    if CommandLine.arguments.contains("multiplex") {
        try await multiplexing().serve(host: host, port: .init(0))
    } else if CommandLine.arguments.contains("run") {
        await (try responder.bind(host: host, port: 0)).run()
    } else {
        try await responder.serve(host: host, port: .init(0))
    }
#endif
