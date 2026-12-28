#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import IETF_RFC_9112
    import IETF_RFC_9113
    import Stream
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

        @Test
        func `the opening of HTTP2 is known only once all of it has come`() throws {
            let opening = IETF.RFC.`9113`.Connection.preface
            var decoder = HTTP.Server.Responder.Decoder(preface: opening)
            _ = try decoder.decode(opening.span)
            for count in 1..<opening.count {
                guard case .more(consumed: 0) = try decoder.decode(opening.span.extracting(first: count)) else {
                    Issue.record("\(count) bytes of the opening were taken for something else")
                    return
                }
            }
            guard case .message(.multiplexed, consumed: 0) = try decoder.decode(opening.span) else {
                Issue.record("the whole opening was not known")
                return
            }
        }

        @Test
        func `a request that begins as the opening of HTTP2 does is a request`() throws {
            let input = [Byte](utf8: "PRI / HTTP/1.1\r\nHost: localhost\r\n\r\n")
            var decoder = HTTP.Server.Responder.Decoder(preface: IETF.RFC.`9113`.Connection.preface)
            _ = try decoder.decode(input.span)
            guard case .message(.request(.head(let head)), _) = try decoder.decode(input.span) else {
                Issue.record("the request was not read")
                return
            }
            #expect(head.line.method.rawValue == "PRI")
        }
    }
#endif
