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

    let host = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
    if CommandLine.arguments.contains("run") {
        await (try responder.bind(host: host, port: 0)).run()
    } else {
        try await responder.serve(host: host, port: .init(0))
    }
#endif
