#if Hummingbird
    import Byte
    import HTTP
    import HTTPTypes
    import HTTP_Server
    import HTTP_Server_Hummingbird
    import Hummingbird
    import HummingbirdTesting
    import IETF_RFC_9110
    import Testing

    @Suite
    struct `Responder Tests` {
        static let responder = HTTP.Server.Responder(
            limit: { _ in 8 },
            answer: { request in
                let host = request.headers[.host].first?.rawValue ?? ""
                return IETF.RFC.`9110`.Message.Response(
                    status: .ok,
                    headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: "text/plain"))],
                    content: [Byte](utf8: "\(request.method.rawValue) \(host) \((request.content ?? []).count)")
                )
            }
        )

        @Test(.timeLimit(.minutes(1)))
        func `a request reaches the answer as an RFC 9110 request, with its host, and its answer goes back`() async throws {
            let application = Application(responder: Self.responder)
            try await application.test(.live) { client in
                try await client.execute(uri: "/apps", method: .post, headers: [.contentType: "text/plain"], body: ByteBuffer(string: "four")) { response in
                    #expect(response.status == .ok)
                    let text = String(buffer: response.body)
                    #expect(text == "POST localhost 4")
                    #expect(response.headers[.contentType] == "text/plain")
                }
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `a body over the limit is refused with 413 and never reaches the answer`() async throws {
            let application = Application(responder: Self.responder)
            try await application.test(.router) { client in
                try await client.execute(uri: "/apps", method: .post, body: ByteBuffer(string: "more than eight bytes")) { response in
                    #expect(response.status == .contentTooLarge)
                }
            }
        }
    }
#endif
