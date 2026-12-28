#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    @testable import HTTP_Server_Socket
    import Testing

    @Suite struct `HTTP.Server.Responder.Exchanges Tests` {
        @Test
        func `once told to stop it takes no new exchange, and a connection that switches is told at once`() async {
            let exchanges = HTTP.Server.Responder.Exchanges(on: Moved())
            #expect(exchanges.busy(0))
            #expect(exchanges.idle(0))
            exchanges.drain(within: nil)
            #expect(!exchanges.busy(0))
            #expect(!exchanges.idle(0))
            await exchanges.switched(0).ended()
        }

        @Test
        func `a connection that switches after the time to stop is over is cancelled`() async {
            let exchanges = HTTP.Server.Responder.Exchanges(on: Moved())
            exchanges.expire()
            exchanges.start { id in
                _ = exchanges.switched(id)
                #expect(Task.isCancelled)
            }
            await exchanges.ended()
        }

        @Test(arguments: [true, false])
        func `an answer that begins to stream once streams have been ended is cancelled`(isExpired: Bool) async {
            let exchanges = HTTP.Server.Responder.Exchanges(on: Moved())
            if isExpired { exchanges.expire() } else { exchanges.stop(within: nil) }
            exchanges.start { id in
                exchanges.streaming(id)
                #expect(Task.isCancelled)
            }
            await exchanges.ended()
        }

        @Test
        func `a request to stop lets an answer that begins to stream go on`() async {
            let exchanges = HTTP.Server.Responder.Exchanges(on: Moved())
            exchanges.drain(within: nil)
            exchanges.start { id in
                exchanges.streaming(id)
                #expect(!Task.isCancelled)
            }
            await exchanges.ended()
        }
    }
#endif
