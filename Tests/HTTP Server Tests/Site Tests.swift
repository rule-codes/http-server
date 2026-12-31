import Byte
import HTTP
import HTTP_Server
import IANA_Media_Types
import IETF_RFC_3986
import IETF_RFC_7034
import IETF_RFC_9110
import IETF_RFC_9111
import Testing
import W3C_CSP
import WHATWG_HTML_Cross_Origin_Opener_Policy

typealias Answer = IETF.RFC.`9110`.Message.Response<[Byte]>

func field(_ answer: Answer, _ name: String) -> [String] {
    answer.headers[IETF.RFC.`9110`.Field.Name(unchecked: name)].map(\.text)
}

@Suite
struct `Site Tests` {
    static let policy = W3C.CSP.Policy(
        W3C.CSP.Directive(.defaultSrc, sources: [.self]),
        W3C.CSP.Directive(.objectSrc, sources: [.none])
    )

    @Test
    func `the security fields replace fields of the same name and leave out what the site does not want`() {
        var answer = Answer(text: "hi")
        answer.headers.append(IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "Referrer-Policy"), value: IETF.RFC.`9110`.Field.Value(unchecked: "unsafe-url")))
        answer.secure(HTTP.Server.Security(content: Self.policy))
        #expect(field(answer, "Strict-Transport-Security") == ["max-age=31536000"])
        #expect(field(answer, "X-Content-Type-Options") == ["nosniff"])
        #expect(field(answer, "Referrer-Policy") == ["strict-origin-when-cross-origin"])
        #expect(field(answer, "Content-Security-Policy") == ["default-src 'self'; object-src 'none'"])
        #expect(field(answer, "X-Frame-Options").isEmpty)
        #expect(field(answer, "Cross-Origin-Opener-Policy").isEmpty)
    }

    @Test
    func `a site on plain HTTP sends no Strict-Transport-Security`() {
        var answer = Answer(text: "hi")
        answer.secure(HTTP.Server.Security(transport: nil, content: Self.policy, opener: .init(.sameOrigin), framing: .forbidden))
        #expect(field(answer, "Strict-Transport-Security").isEmpty)
        #expect(field(answer, "X-Frame-Options") == ["DENY"])
        #expect(field(answer, "Cross-Origin-Opener-Policy") == ["same-origin"])
    }

    @Test
    func `only pages and JSON documents are kept out of an index`() {
        var page = Answer(status: .ok, type: .html.utf8)
        var data = Answer(status: .ok, type: .json)
        var text = Answer(text: "hi")
        page.unindex()
        page.unindex()
        data.unindex()
        text.unindex()
        #expect(field(page, "X-Robots-Tag") == ["noindex"])
        #expect(!page.isIndexed)
        #expect(field(data, "X-Robots-Tag") == ["noindex"])
        #expect(text.isIndexed && field(text, "X-Robots-Tag").isEmpty)
        page.index()
        #expect(page.isIndexed)
    }

    @Test
    func `a personal answer is not stored unless it already says how, and a fingerprinted one lasts a year`() {
        var personal = Answer(text: "hi")
        personal.personalize()
        #expect(field(personal, "Cache-Control") == ["no-store"])
        var said = Answer(text: "hi")
        said.last()
        said.personalize()
        #expect(field(said, "Cache-Control") == ["max-age=31536000, public, immutable"])
    }

    @Test
    func `an asset answers its path, and an old fingerprint of it answers 404`() throws {
        let type = IETF.RFC.`9110`.MediaType.css
        let assets = HTTP.Server.Assets(
            [
                HTTP.Server.Asset(path: try IETF.RFC.`3986`.URI.Path("/style.abc.css"), type: type, content: [Byte](utf8: "a{}"), lasting: true),
                HTTP.Server.Asset(path: try IETF.RFC.`3986`.URI.Path("/icon.png"), type: type, content: []),
            ],
            fingerprints: [HTTP.Server.Fingerprint(prefix: "/style.", suffix: ".css")]
        )
        let current = try #require(assets.answer(try IETF.RFC.`3986`.URI.Path("/style.abc.css")))
        #expect(current.status == .ok && current.content == [Byte](utf8: "a{}"))
        #expect(field(current, "Cache-Control") == ["max-age=31536000, public, immutable"])
        #expect(field(try #require(assets.answer(try IETF.RFC.`3986`.URI.Path("/icon.png"))), "Cache-Control").isEmpty)
        #expect(assets.answer(try IETF.RFC.`3986`.URI.Path("/style.old.css"))?.status == .notFound)
        #expect(assets.answer(try IETF.RFC.`3986`.URI.Path("/other")) == nil)
    }

    @Test
    func `a request reads an asset by its path with GET or HEAD, and with no other method`() throws {
        let assets = HTTP.Server.Assets([HTTP.Server.Asset(path: try IETF.RFC.`3986`.URI.Path("/icon.png"), type: .png, content: [])])
        func asked(_ method: HTTP.Method, _ target: Swift.String) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
            IETF.RFC.`9110`.Message.Request(method: method, target: .init(unchecked: target), headers: [], content: nil)
        }
        #expect(assets.answer(asked(.get, "/icon.png?v=1"))?.status == .ok)
        #expect(assets.answer(asked(.head, "/icon.png"))?.status == .ok)
        #expect(assets.answer(asked(.post, "/icon.png")) == nil)
    }

    @Test(arguments: [
        ("/about/", "/about"), ("/packages/rule-codes//?a=b/", "/packages/rule-codes?a=b/"),
        ("//other.host/", "/other.host"), ("/\\other.host/", "/other.host"), ("//", "/"),
    ])
    func `an address that ends in a slash moves permanently to the one without it, on the same host`(asked: String, moved: String) throws {
        for method in [HTTP.Method.get, .head] {
            let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: method, target: .init(unchecked: asked), headers: [], content: nil)
            let answer = try #require(Answer(unslashing: request))
            #expect(answer.status == .permanentRedirect)
            #expect(field(answer, "Location") == [moved])
        }
    }

    @Test(arguments: [("/", HTTP.Method.get), ("/about", .get), ("/about?next=/", .get), ("/hooks/", .post)])
    func `the root, an address without a last slash and a request that writes do not move`(asked: String, method: HTTP.Method) {
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: method, target: .init(unchecked: asked), headers: [], content: nil)
        #expect(Answer(unslashing: request) == nil)
    }

    @Test
    func `the www name and each alias move permanently to the same target on the canonical host`() throws {
        let canonical = try #require(HTTP.Server.Canonical(origin: try IETF.RFC.`3986`.URI("https://rule.law/"), aliases: ["Rule-Law.nl"]))
        func asked(_ host: String) throws -> IETF.RFC.`9110`.Message.Request<[Byte]> {
            var request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: .origin(path: try .init("/a"), query: try .init("b=1")))
            request.headers.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: host)))
            return request
        }
        for host in ["www.rule.law", "rule-law.nl:443", "WWW.rule-law.nl"] {
            let moved = try #require(canonical.answer(try asked(host)), "\(host)")
            #expect(moved.status == .movedPermanently)
            #expect(field(moved, "Location") == ["https://rule.law/a?b=1"])
        }
        #expect(try canonical.answer(asked("rule.law")) == nil)
        #expect(try canonical.answer(asked("feed.rule.law")) == nil)
    }

    @Test
    func `the client is the last address the proxy added`() {
        var headers: IETF.RFC.`9110`.Message.Headers = []
        #expect(HTTP.Server.client(headers) == nil)
        headers.append(IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For"), value: IETF.RFC.`9110`.Field.Value(unchecked: "1.1.1.1, 2.2.2.2")))
        headers.append(IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For"), value: IETF.RFC.`9110`.Field.Value(unchecked: "3.3.3.3,\t 4.4.4.4")))
        #expect(HTTP.Server.client(headers) == "4.4.4.4")
    }

    @Test
    func `a fingerprinted asset is named by its content's tag and lasts`() throws {
        let fingerprint = HTTP.Server.Fingerprint(prefix: "/style.", suffix: ".css")
        let asset = try HTTP.Server.Asset.fingerprinted(fingerprint, type: .css, content: [Byte](utf8: "a"))
        #expect(asset.path == (try IETF.RFC.`3986`.URI.Path("/style.af63dc4c8601ec8c.css")))
        #expect(asset.lasting && fingerprint.contains(asset.path))
    }

    @Test(arguments: ["9.9.9.9", "9.9.9.9,", "1.1.1.1, 9.9.9.9,,"])
    func `the client is read from one address and past trailing commas`(forwarded: String) {
        let headers: IETF.RFC.`9110`.Message.Headers = [
            IETF.RFC.`9110`.Field(name: .init(unchecked: "X-Forwarded-For"), value: .init(unchecked: forwarded))
        ]
        #expect(HTTP.Server.client(headers) == "9.9.9.9")
    }

    @Test
    func `a host name is read without its port, and lowercased unless it is bracketed`() {
        #expect(HTTP.Server.name(ofHost: "Rule.Codes:443") == "rule.codes")
        #expect(HTTP.Server.name(ofHost: "[::1]:8080") == "[::1]")
    }

    @Test
    func `pages and JSON documents are listable, and a type that does not parse is left alone`() {
        #expect(HTTP.Server.isListable(.html) && HTTP.Server.isListable(.json))
        #expect(!HTTP.Server.isListable(.css))
        var answer = Answer(status: .ok, headers: [IETF.RFC.`9110`.Field(name: .contentType, value: .init(unchecked: "nonsense"))], content: [])
        answer.unindex()
        #expect(field(answer, "X-Robots-Tag").isEmpty)
    }

    @Test(arguments: [("noindex", false), ("noarchive", true), ("noarchive, noindex", false), ("noarchive,nosnippet", true), ("noarchive,xnoindex", true)])
    func `an answer is indexed unless a robots directive says noindex`(directives: String, indexed: Bool) {
        let answer = Answer(status: .ok, headers: [IETF.RFC.`9110`.Field(name: .init(unchecked: "X-Robots-Tag"), value: .init(unchecked: directives))], content: [])
        #expect(answer.isIndexed == indexed)
    }

    @Test
    func `caching an answer replaces the cache control it had`() {
        var answer = Answer(text: "hi")
        answer.last()
        var control = IETF.RFC.`9111`.Cache.Control()
        control.noStore = true
        answer.cache(control)
        #expect(field(answer, "Cache-Control") == ["no-store"])
    }

    @Test
    func `a request for the server itself moves to the root of the canonical host`() throws {
        let canonical = try #require(HTTP.Server.Canonical(origin: try IETF.RFC.`3986`.URI("https://rule.law")))
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .options,
            target: .asterisk,
            headers: [IETF.RFC.`9110`.Field(name: .host, value: .init(unchecked: "www.rule.law"))]
        )
        #expect(field(try #require(canonical.answer(request)), "Location") == ["https://rule.law/"])
    }

    @Test
    func `an origin with an empty host has no canonical host`() throws {
        #expect(HTTP.Server.Canonical(origin: try IETF.RFC.`3986`.URI("file:///x")) == nil)
    }

    static func asset(_ path: String, _ content: String, lasting: Bool = false) throws -> HTTP.Server.Asset {
        HTTP.Server.Asset(path: try IETF.RFC.`3986`.URI.Path(path), type: .css, content: [Byte](utf8: content), lasting: lasting)
    }

    static func answer(_ target: IETF.RFC.`9110`.Target, _ method: HTTP.Method = .get, missing: HTTP.Server.Asset? = nil) throws -> Answer {
        let site = HTTP.Server.Site(
            HTTP.Server.Assets([try asset("/index.html", "home"), try asset("/about/index.html", "about"), try asset("/style.css", "a{}", lasting: true)]),
            missing: missing
        )
        return site.answer(IETF.RFC.`9110`.Message.Request<[Byte]>(method: method, target: target, headers: [], content: nil))
    }

    @Test(arguments: [("/", "home"), ("/index.html", "home"), ("/about/", "about"), ("/style.css?v=1", "a{}")])
    func `a site answers a file by its path and a folder by its index`(path: String, content: String) throws {
        let answer = try Self.answer(.init(unchecked: path))
        #expect(answer.status == .ok)
        #expect(answer.content == [Byte](utf8: content))
        #expect(field(answer, "Accept-Ranges") == ["bytes"])
    }

    @Test
    func `a lasting asset of a site is kept a year and any other is asked for again`() throws {
        #expect(try field(Self.answer(.init(unchecked: "/style.css")), "Cache-Control") == ["max-age=31536000, public, immutable"])
        #expect(try field(Self.answer(.init(unchecked: "/")), "Cache-Control") == ["no-cache"])
    }

    @Test
    func `a site answers a file asked with another method 405 and names the two it takes`() throws {
        let answer = try Self.answer(.init(unchecked: "/style.css"), .post)
        #expect(answer.status == .methodNotAllowed)
        #expect(field(answer, "Allow") == ["GET, HEAD"])
        #expect((answer.content ?? []).isEmpty)
        #expect(try Self.answer(.init(unchecked: "/about"), .post).status == .notFound)
    }

    @Test(arguments: [("/about", "/about/"), ("/about?a=1", "/about/?a=1"), ("/about?", "/about/?")])
    func `a site moves a folder asked without its slash to the same target with it`(path: String, location: String) throws {
        let answer = try Self.answer(.init(unchecked: path))
        #expect(answer.status == .permanentRedirect)
        #expect(field(answer, "Location") == [location])
    }

    @Test(arguments: [.asterisk, .init(unchecked: "/nothing"), .init(unchecked: "/nothing/"), .init(unchecked: "/a b")] as [IETF.RFC.`9110`.Target])
    func `a site answers what it does not have 404, with its own page where it has one`(target: IETF.RFC.`9110`.Target) throws {
        let plain = try Self.answer(target)
        #expect(plain.status == .notFound)
        #expect(plain.content == [Byte](utf8: "Not found\n"))
        let stated = try Self.answer(target, missing: Self.asset("/404.html", "nothing here"))
        #expect(stated.status == .notFound)
        #expect(stated.content == [Byte](utf8: "nothing here"))
    }

    @Test
    func `a site with one origin takes a registered name for it and writes it without its last slash`() throws {
        #expect(HTTP.Server.Canonical(only: try IETF.RFC.`3986`.URI("https://127.0.0.1")) == nil)
        #expect(HTTP.Server.Canonical(only: try IETF.RFC.`3986`.URI("https://rule.law//"))?.base == "https://rule.law")
    }

    @Test
    func `a forwarded field of only commas and spaces names no client`() {
        let headers: IETF.RFC.`9110`.Message.Headers = [IETF.RFC.`9110`.Field(name: .init(unchecked: "X-Forwarded-For"), value: .init(unchecked: " , ,"))]
        #expect(HTTP.Server.client(headers) == nil)
    }

    @Test(arguments: [
        ("a.css", "text/css; charset=utf-8"), ("a.b.png", "image/png"), ("a.webmanifest", "application/manifest+json"),
        ("LICENSE", "application/octet-stream"), ("a.unheard", "application/octet-stream"), ("a.", "application/octet-stream"),
    ])
    func `a file is served as the type its extension names, text in UTF-8, and as bytes without one`(name: String, type: String) {
        #expect(IETF.RFC.`9110`.MediaType.served(name).description == type)
    }

    @Test
    func `a field of the site takes the place of the answer's own of that name`() throws {
        let stated = IETF.RFC.`9110`.Field(name: .cacheControl, value: .init(unchecked: "max-age=60"))
        let site = HTTP.Server.Site(HTTP.Server.Assets([try Self.asset("/style.css", "a{}")]), fields: [stated])
        let answer = site.answer(IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: .init(unchecked: "/style.css"), headers: [], content: nil))
        #expect(field(answer, "Cache-Control") == ["max-age=60"])
    }
}
