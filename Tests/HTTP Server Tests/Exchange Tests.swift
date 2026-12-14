import Byte
import HTTP_Server
import IETF_RFC_6265
import IETF_RFC_9110
import Test
import Testing
import Tests_Inline_Snapshot

#if Test
    import HTTP_Server_Test
#endif

@Suite
struct `Exchange Tests` {
    static func field(_ name: IETF.RFC.`9110`.Field.Name, _ value: String) -> IETF.RFC.`9110`.Field {
        IETF.RFC.`9110`.Field(name: name, value: IETF.RFC.`9110`.Field.Value(unchecked: value))
    }

    static func site(_ request: IETF.RFC.`9110`.Message.Request<[Byte]>) async -> IETF.RFC.`9110`.Message.Response<[Byte]> {
        switch (request.method, request.target.reference ?? "") {
        case (.get, "/"):
            var page = IETF.RFC.`9110`.Message.Response(html: "<!doctype html><title>Home</title><h1>Home</h1>")
            page.headers.append(field(.setCookie, "session=f81d4fae; Path=/; HttpOnly"))
            page.headers.append(field(.date, "Mon, 14 Dec 2026 09:00:00 GMT"))
            return IETF.RFC.`9110`.Message.Response(delivering: page, to: request)

        case (.post, "/subscribe"):
            var moved = IETF.RFC.`9110`.Message.Response(redirect: "/thanks")
            moved.headers.append(field(.setCookie, "session=0c9a7b21; Path=/; HttpOnly"))
            return moved

        default:
            return IETF.RFC.`9110`.Message.Response(text: "Not found", status: .notFound)
        }
    }

    static func request(
        _ method: IETF.RFC.`9110`.Method,
        _ target: String,
        headers: IETF.RFC.`9110`.Message.Headers = [],
        content: [Byte]? = nil
    ) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        IETF.RFC.`9110`.Message.Request(
            method: method,
            target: IETF.RFC.`9110`.Target(unchecked: target),
            headers: headers,
            content: content
        )
    }

    static func text(_ exchange: HTTP.Server.Exchange, redacting redaction: HTTP.Server.Exchange.Redaction = .init()) -> String {
        HTTP.Server.Exchange(exchange, redacting: redaction).description
    }

    @Test
    func `the text form is the request and then the response, in RFC 9112's form`() async {
        let exchange = await HTTP.Server.Exchange(
            Self.request(
                .post,
                "/subscribe",
                headers: [Self.field(.host, "example.com"), Self.field(.contentType, "application/x-www-form-urlencoded")],
                content: [Byte](utf8: "email=ada%40example.com")
            ),
            answering: Self.site
        )

        #expect(
            Self.text(exchange) == """
                POST /subscribe HTTP/1.1
                Content-Length: 23
                Content-Type: application/x-www-form-urlencoded
                Host: example.com

                email=ada%40example.com

                HTTP/1.1 303 See Other
                Location: /thanks
                Set-Cookie: session=0c9a7b21; Path=/; HttpOnly
                """
        )
    }

    @Test
    func `fields are written in one order, whatever order the site gave them in`() async {
        let response = IETF.RFC.`9110`.Message.Response<[Byte]>(
            status: .ok,
            headers: [Self.field(.setCookie, "b=2"), Self.field(.contentType, "text/plain"), Self.field(.setCookie, "a=1")]
        )
        let turned = IETF.RFC.`9110`.Message.Response<[Byte]>(
            status: .ok,
            headers: [Self.field(.contentType, "text/plain"), Self.field(.setCookie, "b=2"), Self.field(.setCookie, "a=1")]
        )
        let request = Self.request(.get, "/")

        let first = Self.text(HTTP.Server.Exchange(request: request, response: response))
        let second = Self.text(HTTP.Server.Exchange(request: request, response: turned))

        #expect(first == second)
        #expect(first.hasSuffix("Content-Type: text/plain\nSet-Cookie: b=2\nSet-Cookie: a=1"))
    }

    @Test
    func `a redaction replaces the values that change between runs and keeps the rest`() async {
        let exchange = await HTTP.Server.Exchange(
            Self.request(.get, "/", headers: [Self.field(.cookie, "session=f81d4fae; theme=dark")]),
            answering: Self.site
        )

        let text = Self.text(exchange, redacting: HTTP.Server.Exchange.Redaction(fields: [.date, .etag], cookies: ["session"]))

        #expect(text.contains("Cookie: session=<redacted>; theme=dark"))
        #expect(text.contains("Set-Cookie: session=<redacted>; Path=/; HttpOnly"))
        #expect(text.contains("Date: <redacted>"))
        #expect(text.contains("ETag: <redacted>"))
        #expect(!text.contains("f81d4fae"))
    }

    @Test
    func `a body that is not UTF-8 is written as its number of octets`() async {
        let exchange = await HTTP.Server.Exchange(
            Self.request(.get, "/", headers: [Self.field(.acceptEncoding, "gzip")]),
            answering: { request in
                IETF.RFC.`9110`.Message.Response(
                    delivering: IETF.RFC.`9110`.Message.Response(html: String(repeating: "<p>Home</p>", count: 200)),
                    to: request
                )
            }
        )

        let text = Self.text(exchange, redacting: .changing)

        #expect(text.contains("Content-Encoding: gzip"))
        #expect(text.hasSuffix("(\((exchange.response.content ?? []).count) octets)"))
    }

    @Test
    func `a status without a reason phrase is written with the phrase RFC 9110 gives it`() async {
        let exchange = await HTTP.Server.Exchange(Self.request(.get, "/missing"), answering: Self.site)

        #expect(Self.text(exchange).contains("HTTP/1.1 404 Not Found\n"))
    }

    #if Test
        @Test
        func `the home page's exchange matches its recorded snapshot`() async {
            let exchange = await HTTP.Server.Exchange(
                Self.request(.get, "/", headers: [Self.field(.host, "example.com"), Self.field(.cookie, "session=f81d4fae")]),
                answering: Self.site
            )

            let expectation = await snapshot(
                as: .exchange(redacting: HTTP.Server.Exchange.Redaction(fields: [.date], cookies: ["session"])),
                named: "home",
                record: .missing,
                { exchange }
            )

            #expect(expectation.isPassing)
        }
    #endif
}
