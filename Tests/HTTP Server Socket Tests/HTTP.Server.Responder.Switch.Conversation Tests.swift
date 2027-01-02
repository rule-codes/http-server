#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import HTTP_Server_Socket_Test_Support
    import Standard_Library_Extensions_Test_Support
    import Testing

    @Suite(.hang)
    struct `HTTP.Server.Responder.Switch.Conversation Tests` {
        @Test
        func `a conversation returns once its peer has gone`() async {
            #expect(await HTTP.Server.Responder.Switch.Laws.ends(Parrot()))
        }
    }
#endif
