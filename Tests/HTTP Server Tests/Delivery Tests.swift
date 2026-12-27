import Byte
import HTTP_Server
import IANA_Media_Types
import IETF_RFC_1952
import IETF_RFC_9110
import Testing

@Suite
struct `Delivery Tests` {
    let page = IETF.RFC.`9110`.Message.Response<[Byte]>(
        status: .ok,
        headers: [
            IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: "text/css; charset=utf-8")),
            IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "public, max-age=31536000, immutable")),
        ],
        content: [Byte](utf8: String(repeating: "body { margin: 0 } ", count: 400))
    )

    static func tag(_ body: [Byte]) -> IETF.RFC.`9110`.Representation.Validator.EntityTag {
        .strong("length-\(body.count)")
    }

    func request(
        _ method: IETF.RFC.`9110`.Method = .get,
        encodings: String? = nil,
        holding: String? = nil,
        matching: String? = nil
    ) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        var headers = IETF.RFC.`9110`.Message.Headers()
        if let encodings {
            headers.append(IETF.RFC.`9110`.Field(name: .acceptEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: encodings)))
        }
        if let holding {
            headers.append(IETF.RFC.`9110`.Field(name: .ifNoneMatch, value: IETF.RFC.`9110`.Field.Value(unchecked: holding)))
        }
        if let matching {
            headers.append(IETF.RFC.`9110`.Field(name: .ifMatch, value: IETF.RFC.`9110`.Field.Value(unchecked: matching)))
        }
        return IETF.RFC.`9110`.Message.Request(method: method, target: IETF.RFC.`9110`.Target(unchecked: "/style.css"), headers: headers)
    }

    @Test
    func `a lasting answer's cache control is the site's directives, written in RFC 9111's order`() {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(), tag: Self.tag)
        #expect(delivered.headers[.cacheControl].map(\.text) == ["max-age=31536000, public, immutable"])
    }

    @Test(arguments: ["gzip", "gzip, deflate, br", "br;q=1.0, gzip;q=0.8", "*"])
    func `text goes out gzipped to a reader that takes gzip`(encodings: String) {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: encodings), tag: Self.tag)
        let body = (delivered.content ?? []).map(\.bitPattern)
        #expect(delivered.headers[.contentEncoding].map(\.text) == ["gzip"])
        #expect(body.starts(with: [0x1F, 0x8B]) && body.count < (page.content ?? []).count / 3)
        #expect(delivered.headers[.vary].map(\.text) == ["accept-encoding"])
    }

    @Test
    func `a gzipped page is one RFC 1952 member that inflates back to the page`() throws {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: "gzip"), tag: Self.tag)
        let sent = try #require(delivered.content)
        let members = try IETF.RFC.`1952`.members(sent)
        #expect(members.map(\.content) == [try #require(page.content)])
    }

    @Test(arguments: [nil, "identity", "gzip;q=0", "br"])
    func `text goes out as it is to a reader that does not take gzip`(encodings: String?) {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: encodings), tag: Self.tag)
        #expect(delivered.headers[.contentEncoding].isEmpty && delivered.content == page.content)
    }

    @Test
    func `a reader that holds the answer already gets 304 and no body`() throws {
        let first = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: "gzip"), tag: Self.tag)
        let tag = try #require(first.headers[.etag].first?.text)
        let again = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: "gzip", holding: tag), tag: Self.tag)
        #expect(again.status == .notModified && (again.content ?? []).isEmpty)
        let plain = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(holding: tag), tag: Self.tag)
        #expect(plain.status == .ok && plain.content == page.content, "a gzipped copy's tag is not the plain copy's")
    }

    @Test(arguments: [IETF.RFC.`9110`.Method.post, .put, .delete])
    func `a held tag is a failed precondition to any method but GET and HEAD`(_ method: IETF.RFC.`9110`.Method) throws {
        let first = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(), tag: Self.tag)
        let tag = try #require(first.headers[.etag].first?.text)
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(method, holding: tag), tag: Self.tag)
        #expect(delivered.status == .preconditionFailed && (delivered.content ?? []).isEmpty)
        let head = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(.head, holding: tag), tag: Self.tag)
        #expect(head.status == .notModified)
        let replaced = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(method, matching: "\"before\""), tag: Self.tag)
        #expect(replaced.status == .ok, "the handler has changed the representation that If-Match named")
    }

    @Test
    func `an answer whose precondition fails is empty and so names no encoding`() {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: "gzip", matching: "\"before\""), tag: Self.tag)
        #expect(delivered.status == .preconditionFailed && (delivered.content ?? []).isEmpty)
        #expect(delivered.headers[.contentEncoding].isEmpty)
    }

    @Test
    func `an answer keeps the reason it states, and one with another status states none`() throws {
        let fine = IETF.RFC.`9110`.Status.Reason([Byte](utf8: "Fine"))
        let stated = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, reason: fine, headers: [], content: [Byte](utf8: "a"))
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: stated, to: request(), tag: Self.tag)
        #expect(delivered.reason == fine)
        let tag = try #require(delivered.headers[.etag].first?.text)
        let again = IETF.RFC.`9110`.Message.Response(delivering: stated, to: request(holding: tag), tag: Self.tag)
        #expect(again.status == .notModified)
        #expect(again.reason != fine)
    }

    @Test
    func `a held tag on a later field line counts`() throws {
        let first = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(), tag: Self.tag)
        let tag = try #require(first.headers[.etag].first?.text)
        var asked = request(holding: "\"other\"")
        asked.headers.append(IETF.RFC.`9110`.Field(name: .ifNoneMatch, value: IETF.RFC.`9110`.Field.Value(unchecked: tag)))
        #expect(IETF.RFC.`9110`.Message.Response(delivering: page, to: asked, tag: Self.tag).status == .notModified)
    }

    @Test
    func `an answer without cache control is revalidated and tagged`() throws {
        var fresh = page
        fresh.headers.remove(.cacheControl)
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: fresh, to: request(), tag: Self.tag)
        #expect(delivered.headers[.cacheControl].map(\.text) == ["no-cache"])
        let tag = try #require(delivered.headers[.etag].first?.text)
        #expect(tag.hasPrefix("\"") && tag.hasSuffix("\""))
    }

    @Test
    func `a personal answer is not stored and carries no tag`() {
        var personal = page
        personal.headers.remove(.cacheControl)
        personal.headers.append(IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store")))
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: personal, to: request(holding: "*"), tag: Self.tag)
        #expect(delivered.headers[.etag].isEmpty && delivered.status == .ok)
    }

    @Test
    func `a negotiated answer varies on its language and its encoding`() {
        var negotiated = page
        negotiated.headers.append(IETF.RFC.`9110`.Field(name: .vary, value: IETF.RFC.`9110`.Field.Value(unchecked: "Accept-Language")))
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: negotiated, to: request(), tag: Self.tag)
        #expect(delivered.headers[.vary].map(\.text) == ["accept-language, accept-encoding"])
    }

    @Test
    func `a picture is never gzipped and varies on nothing`() {
        let picture = IETF.RFC.`9110`.Message.Response<[Byte]>(
            status: .ok,
            headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: "image/png"))],
            content: [Byte](repeating: Byte(bitPattern: 0), count: 4096)
        )
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: picture, to: request(encodings: "gzip"), tag: Self.tag)
        #expect(delivered.headers[.contentEncoding].isEmpty && delivered.headers[.vary].isEmpty)
    }

    @Test
    func `the tag is the one the caller names, and the gzipped copy's adds -gzip`() throws {
        let plain = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(), tag: Self.tag)
        let gzipped = IETF.RFC.`9110`.Message.Response(delivering: page, to: request(encodings: "gzip"), tag: Self.tag)
        #expect(plain.headers[.etag].first?.text == "\"length-\((page.content ?? []).count)\"")
        #expect(gzipped.headers[.etag].first?.text == "\"length-\((page.content ?? []).count)-gzip\"")
    }

    func ranged(_ range: String, _ method: IETF.RFC.`9110`.Method = .get) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        var asked = request(method)
        asked.headers.append(IETF.RFC.`9110`.Field(name: .range, value: IETF.RFC.`9110`.Field.Value(unchecked: range)))
        return asked
    }

    @Test(arguments: [(IETF.RFC.`9110`.Method.head, "bytes=0-1"), (.get, "lines=0-1"), (.get, "bytes=0-1,4-5")])
    func `a range asked with HEAD, in another unit or in more than one part is answered whole`(method: IETF.RFC.`9110`.Method, range: String) {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: page, to: ranged(range, method), tag: Self.tag)
        #expect(delivered.status == .ok)
        #expect(delivered.headers[.contentRange].isEmpty)
        #expect(delivered.content == page.content)
    }

    @Test(arguments: [("bytes=0-0", "0"), ("bytes=9-9", "9"), ("bytes=0-9", "0123456789"), ("bytes=4-99", "456789")])
    func `a range is answered from its first position to its last, both included`(range: String, part: String) {
        let delivered = IETF.RFC.`9110`.Message.Response(delivering: Answer(text: "0123456789"), to: ranged(range), tag: Self.tag)
        #expect(delivered.status == .partialContent)
        #expect(delivered.content == [Byte](utf8: part))
    }

    @Test
    func `an answer that is not to be stored has no tag to hold a range against, so it is answered whole`() {
        var personal = Answer(text: "0123456789")
        personal.personalize()
        var asked = ranged("bytes=2-4")
        #expect(IETF.RFC.`9110`.Message.Response(delivering: personal, to: asked).content == [Byte](utf8: "234"))
        asked.headers.append(IETF.RFC.`9110`.Field(name: .ifRange, value: IETF.RFC.`9110`.Field.Value(unchecked: "\"any\"")))
        let whole = IETF.RFC.`9110`.Message.Response(delivering: personal, to: asked)
        #expect(whole.status == .ok)
        #expect(whole.content == personal.content)
    }

    @Test
    func `each page is gzipped as itself, also when more pages go out than the server keeps`() throws {
        for number in 0...HTTP.Server.Delivery.capacity {
            let text = "\(number) " + String(repeating: "a", count: HTTP.Server.Delivery.smallest)
            let sent = IETF.RFC.`9110`.Message.Response(delivering: Answer(text: text), to: request(encodings: "gzip"))
            #expect(try IETF.RFC.`1952`.members(try #require(sent.content)).map(\.content) == [[Byte](utf8: text)])
        }
    }
}

@Suite
struct `Builder Tests` {
    @Test
    func `text is plain UTF-8 with the status asked for`() {
        let answer = IETF.RFC.`9110`.Message.Response<[Byte]>(text: "Not found\n", status: .notFound)
        #expect(answer.status == .notFound)
        #expect(answer.headers[.contentType].map(\.text) == ["text/plain; charset=utf-8"])
        #expect(answer.content == [Byte](utf8: "Not found\n"))
    }

    @Test
    func `a typed body carries its media type`() {
        let answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, type: .png, content: [Byte](repeating: Byte(bitPattern: 1), count: 3))
        #expect(answer.headers[.contentType].map(\.text) == ["image/png"])
        #expect(answer.content?.count == 3)
    }

    @Test
    func `a redirect is 303 and a move is 308, each to its location with no body`() {
        let redirect = IETF.RFC.`9110`.Message.Response<[Byte]>(redirect: "/account")
        let moved = IETF.RFC.`9110`.Message.Response<[Byte]>(moved: "https://example.com/")
        #expect(redirect.status == .seeOther && redirect.headers[.location].map(\.text) == ["/account"])
        #expect(moved.status == .permanentRedirect && moved.headers[.location].map(\.text) == ["https://example.com/"])
        #expect((redirect.content ?? []).isEmpty && (moved.content ?? []).isEmpty)
    }

    @Test
    func `typed HTML and JSON responses set content type, unstored, and unindexed`() {
        let html = IETF.RFC.`9110`.Message.Response(html: "<h1>Hi</h1>").unstored().unindexed()
        #expect(html.status == .ok)
        #expect(html.headers[.contentType].first?.description == "text/html; charset=utf-8")
        #expect(html.headers[.cacheControl].first?.description == "no-store")
        #expect(html.headers[IETF.RFC.`9110`.Field.Name(unchecked: "X-Robots-Tag")].first?.description == "noindex")

        let json = IETF.RFC.`9110`.Message.Response(json: #"{"ok":true}"#, status: .created)
        #expect(json.status == .created)
        #expect(json.headers[.contentType].first?.description == "application/json; charset=utf-8")
    }

    @Test
    func `a delivery tag is the FNV-1a hash of the bytes, strong, in sixteen hex digits`() {
        #expect(HTTP.Server.Delivery.tag([]).value == "cbf29ce484222325")
        #expect(HTTP.Server.Delivery.tag([Byte](utf8: "a")).value == "af63dc4c8601ec8c")
        #expect(!HTTP.Server.Delivery.tag([]).isWeak)
    }

    @Test
    func `an answer with no body and no type is delivered empty, tagged by the default tag`() {
        let answer = Answer(status: .ok, headers: [], content: nil)
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: .init(unchecked: "/"))
        let delivered = Answer(delivering: answer, to: request)
        #expect((delivered.content ?? []).isEmpty)
        #expect(field(delivered, "ETag") == ["\"cbf29ce484222325\""])
        #expect(field(delivered, "Cache-Control") == ["no-cache"])
        #expect(field(delivered, "Vary").isEmpty)
    }

    @Test
    func `an answer that is not to be stored is gzipped afresh and carries no tag`() throws {
        var answer = Answer(html: String(repeating: "<p>personal</p>", count: 200))
        answer.personalize()
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .get,
            target: .init(unchecked: "/"),
            headers: [IETF.RFC.`9110`.Field(name: .acceptEncoding, value: .init(unchecked: "gzip"))]
        )
        let delivered = Answer(delivering: answer, to: request)
        #expect(field(delivered, "Content-Encoding") == ["gzip"])
        #expect((try #require(delivered.content)).prefix(2).map(\.bitPattern) == [0x1f, 0x8b])
        #expect(field(delivered, "ETag").isEmpty)
        #expect(field(delivered, "Cache-Control") == ["no-store"])
    }
}

@Suite
struct `Tag Tests` {
    @Test(
        arguments: [
            ("", "cbf29ce484222325"),
            ("a", "af63dc4c8601ec8c"),
            ("foobar", "85944171f73967e8"),
            ("asset-6400", "0a5a37bd2e1f2c38"),
        ]
    )
    func `the tag of known bytes is their 64-bit FNV-1a in sixteen hex digits`(text: String, tag: String) {
        #expect(HTTP.Server.Delivery.tag([Byte](utf8: text)) == .strong(tag))
    }
}
