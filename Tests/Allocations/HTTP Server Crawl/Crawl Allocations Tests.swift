#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import HTTP_Server
    import HTTP_Server_Crawl
    import Testing

    extension Allocations {
        @Test
        func `a crawl builds its pages, its queue and its texts`() {
            Self.record("HTTP.Server.Crawl.init(origin:start:follows:limit:answer:)", expected: 52) {
                Benchmark.consume(await HTTP.Server.Crawl(origin: "http://a", answer: { _ in IETF.RFC.`9110`.Message.Response(html: "<a href=\"/b\">b</a>") }))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `an address of a crawl is its origin and a path`() async {
            let crawl = await HTTP.Server.Crawl(origin: "http://a", answer: { _ in IETF.RFC.`9110`.Message.Response(html: "<a href=\"/b\">b</a>") })
            Self.record("HTTP.Server.Crawl.address(_:)", expected: 1) {
                Benchmark.consume(crawl.address(IETF.RFC.`9110`.Target(unchecked: "/a")))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `the indexed pages of a crawl are a new sorted list`() async {
            let crawl = await HTTP.Server.Crawl(origin: "http://a", answer: { _ in IETF.RFC.`9110`.Message.Response(html: "<a href=\"/b\">b</a>") })
            Self.record("HTTP.Server.Crawl.indexed", expected: 5) {
                Benchmark.consume(crawl.indexed)
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `opening a path reads it against the robots rules`() async {
            let crawl = await HTTP.Server.Crawl(origin: "http://a", answer: { _ in IETF.RFC.`9110`.Message.Response(html: "<a href=\"/b\">b</a>") })
            Self.record("HTTP.Server.Crawl.open(_:)", expected: 1) {
                Benchmark.consume(crawl.open(IETF.RFC.`9110`.Target(unchecked: "/a")))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func `the violations of a crawl are a new list built from its pages`() async {
            let crawl = await HTTP.Server.Crawl(origin: "http://a", answer: { _ in IETF.RFC.`9110`.Message.Response(html: "<a href=\"/b\">b</a>") })
            Self.record("HTTP.Server.Crawl.violations()", expected: 25) {
                Benchmark.consume(crawl.violations())
            }
        }

        @Test
        func `an attribute of a tag is read from its dictionary`() throws {
            let tags = HTTP.Server.Crawl.Tag.all(in: "<a href=\"/b\">")
            let tag = try #require(tags.first)
            Self.record("HTTP.Server.Crawl.Tag.subscript(_:)", expected: 0) {
                Benchmark.consume(tag["href"])
            }
        }

    }
#endif
