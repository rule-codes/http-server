#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import Testing

    @Suite struct `HTTP.Server.Event Tests` {
        @Test(arguments: [
            (HTTP.Server.Event.started(host: "127.0.0.1", port: 80), "listening on 127.0.0.1:80"),
            (.answered(method: "GET", path: "/a", status: 200, after: .microseconds(1_999)), "GET /a 200 1 ms"),
            (.cut(method: "POST", path: "/b", status: 503, after: .seconds(30)), "POST /b cut off after 30000 ms, 503 sent"),
            (.cut(method: "POST", path: "/b", status: nil, after: .seconds(30)), "POST /b cut off after 30000 ms, no status sent"),
            (.refused(status: 414), "refused a request, 414 sent"),
            (.refused(status: nil), "refused a request, no status sent"),
            (.unwritable(method: "GET", path: "/c"), "GET /c refused its own answer: its head or trailers cannot be written"),
            (.stopped, "stopped"),
        ])
        func `an event reads as one line, with whole milliseconds`(event: HTTP.Server.Event, line: String) {
            #expect(event.description == line)
        }
    }
#endif
