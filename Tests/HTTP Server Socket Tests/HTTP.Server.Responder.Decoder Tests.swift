#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import IETF_RFC_9112
    import Testing

    @Suite struct `HTTP.Server.Responder.Decoder Tests` {
        @Test
        func `an input that ends after a request without a body gives the end of that request`() throws {
            let input = [Byte](utf8: "GET / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            var decoder = HTTP.Server.Responder.Decoder()
            _ = try decoder.decode(input.span)
            _ = try decoder.decode(input.span)
            let ended = try decoder.end([Byte]().span)
            let last = try #require(ended)
            guard case .request(.end(let trailers)) = last else {
                Issue.record("the end of the input gave no end of the request")
                return
            }
            #expect(trailers.isEmpty)
        }
    }
#endif
