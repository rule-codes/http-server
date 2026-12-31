#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Byte
    import HTTP_Server
    import IETF_RFC_9110
    import Testing

    extension Allocations {
        static let page = IETF.RFC.`9110`.Message.Response(html: "<p>a</p>")

        static let body = [Byte](utf8: "<p>a</p>")

        @Test
        func `a response from text, html or json builds its header list and its bytes`() {
            Self.record("IETF.RFC.`9110`.Message.Response.init(html:status:)", expected: 2) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response(html: "<p>a</p>"))
            }
            Self.record("IETF.RFC.`9110`.Message.Response.init(json:status:)", expected: 2) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response(json: "{}"))
            }
            Self.record("IETF.RFC.`9110`.Message.Response.init(text:status:)", expected: 2) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response(text: "a"))
            }
        }

        @Test
        func `a redirect builds its header list`() {
            Self.record("IETF.RFC.`9110`.Message.Response.init(redirect:)", expected: 1) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response(redirect: "/a"))
            }
            Self.record("IETF.RFC.`9110`.Message.Response.init(moved:)", expected: 1) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response(moved: "/a"))
            }
        }

        @Test
        func `an address that loses its last slash builds its header list`() {
            let request = IETF.RFC.`9110`.Message.Request<Int>(method: .get, target: IETF.RFC.`9110`.Target(unchecked: "/a/"), headers: [])
            Self.record("IETF.RFC.`9110`.Message.Response.init(unslashing:)", expected: 1) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response<[Byte]>(unslashing: request))
            }
        }

        @Test
        func `a response that is not stored or not indexed builds one new header list`() {
            Self.record("IETF.RFC.`9110`.Message.Response.unstored()", expected: 1) {
                Benchmark.consume(Self.page.unstored())
            }
            Self.record("IETF.RFC.`9110`.Message.Response.unindexed()", expected: 1) {
                Benchmark.consume(Self.page.unindexed())
            }
        }

        @Test
        func `unindexing a page grows its header list once`() {
            Self.record("IETF.RFC.`9110`.Message.Response.unindex()", expected: 1) {
                var page = Self.page
                page.unindex()
                Benchmark.consume(page)
            }
        }

        @Test
        func `a delivery tag builds its text`() {
            Self.record("HTTP.Server.Delivery.tag(_:)", expected: 1) {
                Benchmark.consume(HTTP.Server.Delivery.tag(Self.body))
            }
        }
    }
#endif
