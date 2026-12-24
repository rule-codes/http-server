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

    @Test(arguments: [("noindex", false), ("noarchive", true), ("noarchive, noindex", false), ("noarchive,nosnippet", true)])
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
}
