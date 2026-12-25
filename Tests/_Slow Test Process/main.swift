#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import ISO_9945_Kernel_Terminal
    import Terminal

    let large = [Byte](repeating: Byte(0x61), count: 8 * 1024 * 1024)

    let responder = HTTP.Server.Responder(
        log: { event in
            guard case .started(_, let port) = event else { return }
            do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                try Terminal.Stream.stdout.write([Byte](utf8: "port \(port)\n"))
            } catch {}
        },
        answer: { request -> IETF.RFC.`9110`.Message.Response<[Byte]> in
            let content = request.target.reference == "/large" ? large : [Byte](utf8: "here")
            return IETF.RFC.`9110`.Message.Response(status: .ok, content: content)
        }
    )

    try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0))
#endif
