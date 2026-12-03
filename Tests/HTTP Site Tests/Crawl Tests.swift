import Byte
import HTTP
import HTTP_Delivery
import HTTP_Server
import HTTP_Site
import HTTP_Site_Test_Support
import RFC_9110
import Testing

@Suite
struct `Crawl Tests` {
    static let origin = "https://example.test"

    static func page(_ head: String, _ body: String, indexed: Bool = true) -> Answer {
        var answer = Answer(
            status: .ok,
            type: IETF.RFC.`9110`.MediaType("text", "html", parameters: ["charset": "utf-8"]),
            content: [Byte](utf8: "<html><head>\(head)</head><body>\(body)</body></html>")
        )
        if !indexed { answer.unindex() }
        return answer
    }

    static let words = String(repeating: "A page about something worth reading. ", count: 3)

    static func site(_ path: String) -> Answer {
        let o = origin
        switch path {
        case "/robots.txt": return Answer(text: "User-agent: *\nDisallow: /private\nSitemap: \(o)/sitemap.xml\n")
        case "/sitemap.xml": return Answer(text: "<urlset><url><loc>\(o)</loc></url><url><loc>\(o)/nl</loc></url><url><loc>\(o)/private</loc></url></urlset>")
        case "/":
            return page(
                #"<link rel="canonical" href="\#(o)"><meta name="description" content="\#(words)"><link rel="alternate" hreflang="en" href="\#(o)"><link rel="alternate" hreflang="nl" href="\#(o)/nl"><link rel="alternate" type="application/json" href="/api">"#,
                #"<h1>Home</h1><a href="/nl">nl</a><a href="/gone">gone</a><a href="/moved">moved</a><a href="/hidden">hidden</a>"#
            )
        case "/nl":
            return page(
                #"<link rel="canonical" href="\#(o)/nl"><meta name="description" content="\#(words)"><link rel="alternate" hreflang="nl" href="\#(o)/nl">"#,
                "<h1>Thuis</h1><h1>Twee</h1>"
            )
        case "/private":
            return page(#"<link rel="canonical" href="\#(o)/private"><meta name="description" content="short">"#, "<h1>Private</h1>")
        case "/hidden": return page(#"<link rel="canonical" href="\#(o)/hidden">"#, "", indexed: false)
        case "/api": return Answer(status: .ok, type: IETF.RFC.`9110`.MediaType("application", "json"), content: [Byte](utf8: "{}"))
        case "/moved": return Answer(moved: "/")
        default: return Answer(text: "Not found\n", status: .notFound)
        }
    }

    @Test
    func `a crawl reaches the start, the sitemap and every link, and keeps robots.txt`() async {
        let crawl = await HTTP.Server.Site.Crawl(origin: Self.origin) { Self.site($0) }
        #expect(Set(crawl.pages.keys) == ["/", "/nl", "/private", "/hidden", "/api", "/gone", "/moved"])
        #expect(crawl.sitemap == ["\(Self.origin)", "\(Self.origin)/nl", "\(Self.origin)/private"])
        #expect(crawl.open("/") && !crawl.open("/private/a"))
        #expect(crawl.indexed.map(\.path) == ["/", "/nl", "/private"])
    }

    @Test
    func `each law names the page that breaks it`() async {
        let crawl = await HTTP.Server.Site.Crawl(origin: Self.origin) { Self.site($0) }
        let found = Set(crawl.violations().map { "\($0.path) \($0.law)" })
        let expected: Set<String> = [
            "/ links",  // /gone answers 404 and /moved answers 308
            "/ languages",  // /nl does not list / back
            "/nl heading",
            "/private description",
            "/private open",
            "/api copies",
            "/hidden canonical",
        ]
        #expect(found == expected)
    }
}
