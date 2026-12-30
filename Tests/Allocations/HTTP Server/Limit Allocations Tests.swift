#if (os(macOS) || os(Linux)) && !DEBUG
    import Benchmark
    import Byte
    import HTTP_Place
    import HTTP_Server
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Testing
    import W3C_CSP

    extension Allocations {
        @Test
        func `a fingerprinted asset builds its tag and the path that holds it`() {
            let fingerprint = HTTP.Server.Fingerprint(prefix: "a", suffix: "a")
            let content = [Byte](utf8: "a")
            Self.record("HTTP.Server.Asset.fingerprinted(_:type:content:)", expected: 4) {
                do {
                    Benchmark.consume(try HTTP.Server.Asset.fingerprinted(fingerprint, type: .html, content: content))
                } catch {}
            }
        }

        @Test
        func `a table of assets builds its dictionary`() {
            let list = [HTTP.Server.Asset(path: IETF.RFC.`3986`.URI.Path.empty, type: .html, content: [Byte](utf8: "a"))]
            Self.record("HTTP.Server.Assets.init(_:fingerprints:)", expected: 1) {
                Benchmark.consume(HTTP.Server.Assets(list))
            }
        }

        @Test
        func `an answered asset builds the header list that names its type`() {
            let assets = HTTP.Server.Assets([HTTP.Server.Asset(path: IETF.RFC.`3986`.URI.Path.empty, type: .html, content: [Byte](utf8: "a"))])
            Self.record("HTTP.Server.Assets.answer(_: IETF.RFC.`3986`.URI.Path)", expected: 1) {
                Benchmark.consume(assets.answer(IETF.RFC.`3986`.URI.Path.empty))
            }
        }

        @Test
        func `a probe races its deadline in child tasks`() {
            let health = HTTP.Server.Health([HTTP.Server.Probe(examine: { "a" })])
            Self.record("HTTP.Server.Health.failure()", expected: 28) {
                Benchmark.consume(await health.failure())
            }
        }

        @Test
        func `security fields are a new list and the text of the content policy`() {
            let security = HTTP.Server.Security(content: W3C.CSP.Policy([.upgradeInsecureRequests]))
            Self.record("HTTP.Server.Security.fields", expected: 2) {
                Benchmark.consume(security.fields)
            }
        }

        @Test
        func `securing a response appends its fields, and each long field name is folded to be compared`() {
            let security = HTTP.Server.Security(content: W3C.CSP.Policy([.upgradeInsecureRequests]))
            let response = IETF.RFC.`9110`.Message.Response(status: .ok, type: .html)
            var copy = response
            Self.record("IETF.RFC.`9110`.Message.Response.secure(_:)", expected: 29) {
                Benchmark.consume(copy.secure(security))
            }
        }

        @Test
        func `a site answers with a new response of headers and bytes`() {
            let site = HTTP.Server.Site(HTTP.Server.Assets([HTTP.Server.Asset(path: IETF.RFC.`3986`.URI.Path.empty, type: .html, content: [Byte](utf8: "a"))]))
            let request = IETF.RFC.`9110`.Message.Request<Int>(
                method: .get,
                target: IETF.RFC.`9110`.Target(unchecked: "/a"),
                headers: [IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: "www.a"))]
            )
            Self.record("HTTP.Server.Site.answer(_:)", expected: 3) {
                Benchmark.consume(site.answer(request))
            }
        }

        @Test
        func `a delivered response builds its tag and its new header list`() {
            let response = IETF.RFC.`9110`.Message.Response(status: .ok, type: .html)
            let request = IETF.RFC.`9110`.Message.Request<Int>(
                method: .get,
                target: IETF.RFC.`9110`.Target(unchecked: "/a"),
                headers: [IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: "www.a"))]
            )
            Self.record("IETF.RFC.`9110`.Message.Response.init(delivering:to:tag:)", expected: 11) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response<[Byte]>(delivering: response, to: request))
            }
        }

        @Test
        func `a typed response builds the header list that names its type`() {
            Self.record("IETF.RFC.`9110`.Message.Response.init(status:type:content:)", expected: 1) {
                Benchmark.consume(IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, type: .html))
            }
        }

        @Test
        func `the next chunk with a named isolation is the chunk the body reads`() {
            let chunk = [Byte](utf8: "a")
            var iterator = HTTP.Server.Body(next: { chunk }).makeAsyncIterator()
            Self.record("HTTP.Server.Body.Iterator.next(isolation:)", expected: 0) {
                do {
                    Benchmark.consume(try await iterator.next(isolation: nil))
                } catch {}
            }
        }

        @Test
        func `a moved host is answered with the address it moves to`() throws {
            let origin = try IETF.RFC.`3986`.URI(scheme: .http, authority: IETF.RFC.`3986`.URI.Authority(host: .registeredName("a")), path: ["a"])
            let canonical = try #require(HTTP.Server.Canonical(origin: origin))
            let request = IETF.RFC.`9110`.Message.Request<Int>(
                method: .get,
                target: IETF.RFC.`9110`.Target(unchecked: "/a"),
                headers: [IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: "www.a"))]
            )
            Self.record("HTTP.Server.Canonical.answer(_:)", expected: 1) {
                Benchmark.consume(canonical.answer(request))
            }
        }

        @Test
        func `a place of a request reads its host`() {
            let request = IETF.RFC.`9110`.Message.Request<Int>(
                method: .get,
                target: IETF.RFC.`9110`.Target(unchecked: "/a"),
                headers: [IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: "www.a"))]
            )
            Self.record("HTTP.Place.init(_:domain:first:)", expected: 1) {
                Benchmark.consume(HTTP.Place(request, domain: .root))
            }
        }
    }
#endif
