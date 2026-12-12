public import HTTP_Server

extension HTTP.Server.Crawl {
    public struct Page: Sendable {
        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public let path: String

        public let response: IETF.RFC.`9110`.Message.Response<[Byte]>

        public let html: String

        public let tags: [Tag]

        let origin: String

        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public init(path: String, origin: String, response: IETF.RFC.`9110`.Message.Response<[Byte]>) {
            self.path = path
            self.origin = origin
            self.response = response
            html = Self.isPage(response) ? Self.text(of: response) : ""
            tags = Tag.all(in: html)
        }
    }
}

extension HTTP.Server.Crawl.Page {
    public var status: IETF.RFC.`9110`.Status { response.status }

    public var type: IETF.RFC.`9110`.MediaType? {
        response.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
    }

    public var isPage: Bool { Self.isPage(response) }

    public var isData: Bool { type.map { $0.type.lowercased() == "application" && $0.subtype.lowercased() == "json" } ?? false }

    public var indexed: Bool {
        status == .ok && isPage && response.isIndexed && !meta("robots").contains { $0.contains("noindex") }
    }

    public func meta(_ name: String) -> [String] {
        tags.filter { $0.name == "meta" && $0["name"] == name }.compactMap { $0["content"] }
    }

    public func property(_ name: String) -> [String] {
        tags.filter { $0.name == "meta" && $0["property"] == name }.compactMap { $0["content"] }
    }

    public var title: String? {
        html.firstRange(of: "<title>").flatMap { start in
            html[start.upperBound...].firstRange(of: "</title>").map { Self.decoded(String(html[start.upperBound..<$0.lowerBound])) }
        }
    }

    public var description: String? { meta("description").first }

    public var canonicals: [String] {
        tags.filter { $0.name == "link" && $0["rel"] == "canonical" }.compactMap { $0["href"] }
    }

    public var alternates: [(language: String, address: String)] {
        tags.filter { $0.name == "link" && $0["rel"] == "alternate" && $0["hreflang"] != nil }
            .map { ($0["hreflang"] ?? "", $0["href"] ?? "") }
    }

    public var data: [String] {
        tags.filter { $0.name == "link" && $0["rel"] == "alternate" && $0["type"] == "application/json" }
            .compactMap { $0["href"] }.map { HTTP.Server.Crawl.path($0, origin: origin) }
    }

    public var headings: Int { tags.filter { $0.name == "h1" }.count }

    public var links: [(path: String, rel: String?)] {
        tags.filter { $0.name == "a" }.compactMap { tag in tag["href"].map { (HTTP.Server.Crawl.path($0, origin: origin), tag["rel"]) } }
    }

    public var text: String {
        var body = html.firstRange(of: "<body").map { String(html[$0.lowerBound...]) } ?? html
        for name in ["style", "script"] {
            while let open = body.firstRange(of: "<\(name)"), let close = body[open.upperBound...].firstRange(of: "</\(name)>") {
                body.removeSubrange(open.lowerBound..<close.upperBound)
            }
        }
        return Self.decoded(body.replacing(/<[^>]*>/, with: " ")).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public var weight: Int {
        var rest = html
        while let open = rest.firstRange(of: "<style>"), let close = rest[open.upperBound...].firstRange(of: "</style>") {
            rest.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return rest.utf8.count
    }

    static func isPage(_ response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> Bool {
        response.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
            .map { $0.type.lowercased() == "text" && $0.subtype.lowercased() == "html" } ?? false
    }

    static func text(of response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> String {
        String(decoding: (response.content ?? []).map(\.bitPattern), as: UTF8.self)
    }

    public static func decoded(_ text: String) -> String {
        text.replacing("&lt;", with: "<").replacing("&gt;", with: ">").replacing("&quot;", with: "\"")
            .replacing("&#39;", with: "'").replacing("&apos;", with: "'").replacing("&amp;", with: "&")
    }
}
