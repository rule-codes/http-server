import Byte
import Cardinal
import HTTP
import HTTP_Server
import HTTP_Server_Crawl
import IANA_Media_Types
import IETF_RFC_9110
import Testing

@Suite
struct `Crawl Tests` {
    static let origin = "https://example.test"

    static func page(_ head: String, _ body: String, indexed: Bool = true) -> Answer {
        var answer = Answer(
            status: .ok,
            type: .html.utf8,
            content: [Byte](utf8: "<html><head>\(head)</head><body>\(body)</body></html>")
        )
        if !indexed { answer.unindex() }
        return answer
    }

    static let words = String(repeating: "A page about something worth reading. ", count: 3)

    static func site(_ target: IETF.RFC.`9110`.Target) -> Answer {
        let o = origin
        switch target.reference ?? "" {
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

        case "/api": return Answer(status: .ok, type: .json, content: [Byte](utf8: "{}"))

        case "/moved": return Answer(moved: "/")

        default: return Answer(text: "Not found\n", status: .notFound)
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func `a crawl reaches the start, the sitemap and every link, and keeps robots.txt`() async {
        let crawl = await HTTP.Server.Crawl(origin: Self.origin) { Self.site($0) }
        #expect(Set(crawl.pages.keys.compactMap(\.reference)) == ["/", "/nl", "/private", "/hidden", "/api", "/gone", "/moved"])
        #expect(crawl.sitemap == ["\(Self.origin)", "\(Self.origin)/nl", "\(Self.origin)/private"])
        #expect(crawl.open(.init(unchecked: "/")) && !crawl.open(.init(unchecked: "/private/a")))
        #expect(crawl.indexed.compactMap(\.path.reference) == ["/", "/nl", "/private"])
    }

    @Test(.timeLimit(.minutes(1)))
    func `a crawl stops at its page limit and reads llms.txt`() async {
        let crawl = await HTTP.Server.Crawl(origin: Self.origin, limit: Cardinal(2)) { Self.site($0) }
        #expect(crawl.pages.count == 2)
        #expect(crawl.llms.contains("Not found"))
    }

    @Test
    func `a page reads a robots meta, an alternate without an address and an attribute without a value`() {
        let answer = Self.page(
            #"<meta name="robots" content="noindex"><link rel="alternate" hreflang="nl"><link rel="alternate">"#,
            "<a download href=\"/file\">file</a>"
        )
        let page = HTTP.Server.Crawl.Page(path: .init(unchecked: "/"), origin: Self.origin, response: answer)
        #expect(!page.indexed)
        #expect(page.alternates.map(\.language) == ["nl"])
        #expect(page.alternates.map(\.address) == [""])
        #expect(page.tags.first { $0.name == "a" }?["download"]?.isEmpty == true)
    }

    @Test
    func `a page gives its title, a property, its visible text and its weight without the stylesheet`() {
        let answer = Self.page(
            #"<title>Tea &amp; time</title><meta property="og:title" content="Tea"><style>h1{}</style>"#,
            "<h1>Tea\n  &amp; time</h1><script>run()</script><style>p{}</style>"
        )
        let page = HTTP.Server.Crawl.Page(path: .init(unchecked: "/"), origin: Self.origin, response: answer)
        #expect(page.title == "Tea & time")
        #expect(page.property("og:title") == ["Tea"])
        #expect(page.property("og:image").isEmpty)
        #expect(page.text == "Tea & time")
        #expect(page.weight == page.html.utf8.count - "<style>h1{}</style><style>p{}</style>".utf8.count)
    }

    @Test(arguments: [
        ("a &lt;b&gt; &quot;c&quot; &#39;d&apos; &amp;e", "a <b> \"c\" 'd' &e"),
        ("&amp;lt; &copy; &", "&lt; &copy; &"),
    ])
    func `the five entities of HTML are decoded once, and any other ampersand stays`(encoded: String, decoded: String) {
        #expect(HTTP.Server.Crawl.Page.decoded(encoded) == decoded)
    }

    @Test
    func `a page answer with no body reads as an empty page`() {
        let answer = Answer(status: .ok, type: .html.utf8)
        let empty = Answer(status: .ok, headers: answer.headers, content: nil)
        let page = HTTP.Server.Crawl.Page(path: .init(unchecked: "/"), origin: Self.origin, response: empty)
        #expect(page.isPage && page.html.isEmpty && page.tags.isEmpty)
    }

    @Test
    func `the server itself has no path, so it is never a page of the site`() async {
        let crawl = await HTTP.Server.Crawl(origin: Self.origin, start: [.asterisk, .init(unchecked: "/x")]) { _ in Answer(text: "") }
        #expect(crawl.address(.asterisk) == Self.origin)
        #expect(!crawl.open(.asterisk))
        #expect(crawl.indexed.isEmpty)
    }

    @Test
    func `a listed address the crawl never reached answers 0, and a page with no description has 0 characters`() async {
        let crawl = await HTTP.Server.Crawl(origin: Self.origin, limit: Cardinal.one) { target in
            target.reference == "/sitemap.xml"
                ? Answer(text: "<urlset><url><loc>\(Self.origin)/away</loc></url></urlset>")
                : Self.page("", "<h1>Home</h1>")
        }
        let found = crawl.violations()
        #expect(found.map(\.description).contains("/away: \(HTTP.Server.Crawl.Law.reached.rawValue): answers 0"))
        #expect(found.contains { $0.law == .description && $0.detail == "0 characters" })
    }

    @Test(.timeLimit(.minutes(1)))
    func `each law names the page that breaks it`() async {
        let crawl = await HTTP.Server.Crawl(origin: Self.origin) { Self.site($0) }
        let found = Set(crawl.violations().map { "\($0.path.reference ?? "") \($0.law)" })
        let expected: Set<String> = [
            "/ links",
            "/ languages",
            "/nl heading",
            "/private description",
            "/private open",
            "/api copies",
            "/hidden canonical",
        ]
        #expect(found == expected)
    }
}
