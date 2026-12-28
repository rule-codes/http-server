#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import Testing

    @Suite struct `HTTP.Server.Responder.Error Tests` {
        @Test(arguments: [
            (HTTP.Server.Responder.Error.unbound(host: "localhost", port: 80, reason: "held"), "could not listen on localhost:80: held"),
            (.failed("no descriptor is left"), "no descriptor is left"),
            (.unsupportedAddressMechanism(versionFlag: "1"), "address mechanism not supported: version 1"),
        ])
        func `an error says what went wrong`(error: HTTP.Server.Responder.Error, text: String) {
            #expect(error.description == text)
        }
    }
#endif
