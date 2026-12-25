#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_9110
    import Testing

    @Suite struct `Redaction Tests` {
        func headers(_ fields: [(String, String)]) -> IETF.RFC.`9110`.Message.Headers {
            IETF.RFC.`9110`.Message.Headers(fields.map { IETF.RFC.`9110`.Field(name: .init(unchecked: $0.0), value: .init(unchecked: $0.1)) })
        }

        @Test
        func `the query values the caller names are replaced in a logged event`() {
            let redaction = HTTP.Server.Redaction(query: ["token", "key"])
            let event = HTTP.Server.Event.answered(method: "GET", path: "/hook?token=secret&page=2&key=k#top", status: 200, after: .milliseconds(3))
            #expect(redaction.redacted(event) == .answered(method: "GET", path: "/hook?token=<redacted>&page=2&key=<redacted>#top", status: 200, after: .milliseconds(3)))
            #expect(redaction.redacted(HTTP.Server.Event.cut(method: "GET", path: "/hook?token=t", after: .seconds(1))) == .cut(method: "GET", path: "/hook?token=<redacted>", after: .seconds(1)))
            #expect(redaction.redacted(HTTP.Server.Event.refused(method: "GET", path: "/hook?token=t")) == .refused(method: "GET", path: "/hook?token=<redacted>"))
            #expect(redaction.redacted(HTTP.Server.Event.stopped) == .stopped)
        }

        @Test
        func `a path without a named query field is logged as it is`() {
            let event = HTTP.Server.Event.answered(method: "GET", path: "/search?q=swift", status: 200, after: .zero)
            #expect(HTTP.Server.Redaction().redacted(event) == event)
            #expect(HTTP.Server.Redaction(query: ["token"]).redacted(event) == event)
        }

        @Test
        func `what follows a prefix the caller names is replaced, and every other path is logged as it is`() {
            let redaction = HTTP.Server.Redaction(prefixes: ["/publish/"])
            #expect(redaction.redacted("/publish/https://example.com/hooks/hidden?token=t#top") == "/publish/<redacted>")
            #expect(redaction.redacted("/publish/") == "/publish/")
            #expect(redaction.redacted("/publish") == "/publish")
            #expect(redaction.redacted("/messages/publish/1") == "/messages/publish/1")
        }

        @Test
        func `Authorization and Cookie are replaced unless the caller says otherwise`() {
            let given = headers([("Authorization", "Bearer secret"), ("Cookie", "session=s"), ("Accept", "text/html")])
            #expect(HTTP.Server.Redaction().redacted(given) == headers([("Authorization", "<redacted>"), ("Cookie", "<redacted>"), ("Accept", "text/html")]))
            #expect(HTTP.Server.Redaction(fields: [.init(unchecked: "Accept")]).redacted(given) == headers([("Authorization", "Bearer secret"), ("Cookie", "session=s"), ("Accept", "<redacted>")]))
        }
    }
#endif
