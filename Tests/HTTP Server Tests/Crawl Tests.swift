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

    static func crawl(
        listing listed: [String] = [],
        follows: @Sendable (IETF.RFC.`9110`.Target, HTTP.Server.Crawl.Page) -> Bool = { _, _ in true },
        _ pages: [String: Answer]
    ) async -> HTTP.Server.Crawl {
        let map = listed.map { "<url><loc>\(origin)\($0)</loc></url>" }.joined()
        return await HTTP.Server.Crawl(origin: origin, follows: follows) { target in
            target.reference == "/sitemap.xml"
                ? Answer(text: "<urlset>\(map)</urlset>")
                : target.reference.flatMap { pages[$0] } ?? Answer(text: "Not found\n", status: .notFound)
        }
    }

    static func head(_ path: String, _ rest: String = "") -> String {
        #"<link rel="canonical" href="\#(origin)\#(path)"><meta name="description" content="\#(words)">\#(rest)"#
    }

    static func found(_ crawl: HTTP.Server.Crawl) -> [String] {
        crawl.violations().map { "\($0.path.reference ?? "") \($0.law): \($0.detail)" }
    }

    @Test
    func `a page that is indexed is in the sitemap, and a page in the sitemap is indexed`() async {
        let crawl = await Self.crawl(
            listing: ["/hidden"],
            [
                "/": Self.page(Self.head(""), #"<h1>Home</h1>"#),
                "/hidden": Self.page("", "", indexed: false),
            ]
        )
        #expect(Self.found(crawl) == ["/ listed: indexed, not in the sitemap", "/hidden listed: in the sitemap, not indexed"])
    }

    @Test
    func `a link the crawl did not follow is no violation, and a nofollow link is not judged`() async {
        let crawl = await Self.crawl(
            listing: [""],
            follows: { path, _ in path.reference != "/skipped" },
            ["/": Self.page(Self.head(""), #"<h1>Home</h1><a href="/skipped">a</a><a href="/gone" rel="nofollow">b</a>"#)]
        )
        #expect(crawl.pages[.init(unchecked: "/skipped")] == nil)
        #expect(crawl.pages[.init(unchecked: "/gone")]?.status == .notFound)
        #expect(Self.found(crawl).isEmpty)
    }

    @Test
    func `a link to a page that does not answer 200 is named with its status, and one that does is not`() async {
        let crawl = await Self.crawl(
            listing: ["", "/nl"],
            [
                "/": Self.page(Self.head(""), #"<h1>Home</h1><a href="/nl">nl</a><a href="/gone">gone</a>"#),
                "/nl": Self.page(Self.head("/nl"), "<h1>Thuis</h1>"),
            ]
        )
        #expect(Self.found(crawl) == ["/ links: /gone answers 404"])
    }

    @Test
    func `an indexed page names itself as its one canonical address`() async {
        let crawl = await Self.crawl(listing: ["", "/nl"], ["/": Self.page(Self.head(""), "<h1>Home</h1>"), "/nl": Self.page(Self.head(""), "<h1>Thuis</h1>")])
        #expect(Self.found(crawl) == [#"/nl canonical: ["https://example.test"]"#])
    }

    @Test
    func `a page that names its translations names itself, and its default language needs no answer back`() async {
        let alternates = #"<link rel="alternate" hreflang="x-default" href="\#(Self.origin)/start"><link rel="alternate" hreflang="nl" href="\#(Self.origin)/nl">"#
        let crawl = await Self.crawl(
            listing: ["", "/nl"],
            [
                "/": Self.page(Self.head("", alternates), "<h1>Home</h1>"),
                "/nl": Self.page(Self.head("/nl", #"<link rel="alternate" hreflang="en" href="\#(Self.origin)"><link rel="alternate" hreflang="nl" href="\#(Self.origin)/nl">"#), "<h1>Thuis</h1>"),
            ]
        )
        #expect(Self.found(crawl) == ["/ languages: does not list itself"])
    }

    @Test(arguments: [("", 0), (String(repeating: "a", count: 69), 69), (String(repeating: "a", count: 161), 161)])
    func `a description is 70 to 160 characters`(description: String, count: Int) async {
        func found(_ text: String) async -> [String] {
            Self.found(
                await Self.crawl(
                    listing: [""],
                    ["/": Self.page(#"<link rel="canonical" href="\#(Self.origin)"><meta name="description" content="\#(text)">"#, "<h1>Home</h1>")]
                )
            )
        }
        #expect(await found(description) == ["/ description: \(count) characters"])
        #expect(await found(String(repeating: "a", count: 70)).isEmpty)
        #expect(await found(String(repeating: "a", count: 160)).isEmpty)
    }

    @Test(arguments: [("<br />", ["br"]), ("<br/>", ["br"]), ("<p", []), ("<p <b>", ["p"]), ("a < b", []), ("<h1 class=\"a\" >", ["h1"])])
    func `a tag is read to its end, closed by itself or not, and an unfinished one is no tag`(html: String, names: [String]) {
        #expect(HTTP.Server.Crawl.Tag.all(in: html).map(\.name) == names)
    }

    @Test(arguments: [
        ("<title>T</title><body class=\"a\">one<b>two</b></body>", "one two"),
        ("<body>a<style>p{}</style>b<script>run()</script>c", "abc"),
        ("<body>a<style>b", "a b"), ("<body>a<script>b", "a b"), ("<body>1 < 2", "1 < 2"),
    ])
    func `the text of a page is what stands between its tags, its styles and scripts left out`(html: String, text: String) {
        let answer = Answer(status: .ok, type: .html.utf8, content: [Byte](utf8: html))
        #expect(HTTP.Server.Crawl.Page(path: .init(unchecked: "/"), origin: Self.origin, response: answer).text == text)
    }

    @Test
    func `a page without a body element gives all its text`() {
        let answer = Answer(status: .ok, type: .html.utf8, content: [Byte](utf8: "<h1>Tea</h1> and   cake"))
        #expect(HTTP.Server.Crawl.Page(path: .init(unchecked: "/"), origin: Self.origin, response: answer).text == "Tea and cake")
    }
}
