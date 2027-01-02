#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import HTTP_Server_Socket_Test_Support
    import IETF_RFC_9110
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite(.hang) struct `IETF.RFC.9112 Tests` {
        @Test(arguments: Requirement.allCases)
        func `the server keeps a requirement of RFC 9112 over a socket`(requirement: Requirement) async throws {
            #expect(!requirement.exchanges.isEmpty)
            for exchange in requirement.exchanges {
                let answers = try await Self.answers(to: exchange)
                #expect(answers == exchange.answers, "sent \(Swift.String(reflecting: exchange.sent.prefix(200)))")
            }
        }

        private static func answers(to exchange: Exchange) async throws -> [Exchange.Answer] {
            let events = HTTP.Server.Event.Log()
            let clock = Moved()
            var responder =
                exchange.isRead
                ? HTTP.Server.Responder(limit: { _ in 64 }, deadline: .seconds(3_600), log: events.log, answer: Self.echo)
                : HTTP.Server.Responder(
                    limit: { _ in 1 << 20 },
                    deadline: .seconds(3_600),
                    log: events.log,
                    arriving: { request in .whole(plain("\(Self.host(of: request.headers))||")) }
                )
            responder.clock = clock
            responder.limits.rate = HTTP.Server.Responder.Limits.Rate(grace: .seconds(3_600))
            let (server, port) = try await started(responder, events)
            defer { server.cancel() }
            let client = try #require(HTTP.Server.Client(port: port))
            defer { client.close() }
            if exchange.end == .silence {
                await clock.awaits(60)
                await clock.advance(10)
            }
            _ = await client.push([UInt8](exchange.sent.utf8))
            switch exchange.end {
            case .server:
                break

            case .client:
                client.finish()

            case .silence:
                await clock.awaits(70, times: 2)
                await clock.advance(60)
            }
            let received = await client.read(until: "\u{0}")
            return received.split(separator: "HTTP/1.1 ").map { answer in
                Exchange.Answer(
                    status: Int(answer.prefix(3)) ?? 0,
                    content: answer.split(separator: "\r\n\r\n", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().joined()
                )
            }
        }

        private static func echo(_ request: IETF.RFC.`9110`.Message.Request<[Byte]>) async -> HTTP.Server.Answer {
            var response = plain(
                "\(host(of: request.headers))|\(Swift.String(decoding: request.content ?? [], as: UTF8.self))|"
            )
            if case .origin(let path, _) = request.target, "\(path)".contains("closing") {
                response.headers.append(IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "close")))
            }
            return .whole(response)
        }

        private static func host(of headers: IETF.RFC.`9110`.Message.Headers) -> Swift.String {
            headers[.host].map(\.text).joined(separator: ",")
        }
    }
#endif
