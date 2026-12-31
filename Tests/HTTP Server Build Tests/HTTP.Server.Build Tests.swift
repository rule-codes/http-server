#if Build
    import Byte
    import Git
    import HTTP
    import HTTP_Server
    import HTTP_Server_Build
    import IETF_RFC_9110
    import Testing
    import Time

    @Suite struct `HTTP.Server.Build Tests` {
        static let commit = String(repeating: "a1", count: 20)

        static let started = Time.Instant(secondsSinceUnixEpoch: 1_798_718_000)

        func request(_ path: String, method: IETF.RFC.`9110`.Method = .get) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
            IETF.RFC.`9110`.Message.Request(method: method, target: IETF.RFC.`9110`.Target(unchecked: path))
        }

        @Test(.timeLimit(.minutes(1)))
        func `the answer names the commit and when the server started`() throws {
            let build = HTTP.Server.Build(head: Self.commit + "\n", started: Self.started)
            let answer = try #require(build.answer(request("/build")))
            #expect(answer.status == .ok)
            #expect(answer.content == [Byte](utf8: #"{"commit":"\#(Self.commit)","started":1798718000}"#))
        }

        @Test(.timeLimit(.minutes(1)), arguments: ["", "ref: refs/heads/main", "a1a1a1a"])
        func `a head that names no commit states none`(head: String) throws {
            let answer = try #require(HTTP.Server.Build(head: head, started: Self.started).answer(request("/build")))
            #expect(answer.content == [Byte](utf8: #"{"commit":null,"started":1798718000}"#))
        }

        @Test(.timeLimit(.minutes(1)))
        func `only the build path is answered, and only to a reader`() throws {
            let build = HTTP.Server.Build(head: Self.commit, started: Self.started)
            #expect(build.answer(request("/")) == nil)
            #expect(build.answer(request("/build/other")) == nil)
            #expect(try #require(build.answer(request("/build", method: .post))).status == .methodNotAllowed)
            #expect((try #require(build.answer(request("/build", method: .head))).content ?? []).isEmpty)
        }
    }
#endif
