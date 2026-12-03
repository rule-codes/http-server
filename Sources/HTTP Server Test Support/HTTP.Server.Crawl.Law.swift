public import HTTP
public import HTTP_Server

extension HTTP.Server.Crawl {
    /// The laws a crawl checks on every site.
    public enum Law: String, Sendable, Hashable, CaseIterable {
        case listed = "a page is indexed exactly when the sitemap lists it"
        case canonical = "an indexed page names itself as its canonical, once and in full; another page names none"
        case languages = "an indexed page lists each language version, and each lists it back"
        case description = "an indexed page describes itself in 70 to 160 characters"
        case heading = "an indexed page has one h1"
        case open = "robots.txt opens every indexed page"
        case links = "every link inside the site answers 200 without a redirect"
        case copies = "every JSON copy is noindex"
        case reached = "every address the sitemap lists answers 200"
    }
}

extension HTTP.Server.Crawl.Law {
    /// The law in words.
    public var text: String { rawValue }
}
