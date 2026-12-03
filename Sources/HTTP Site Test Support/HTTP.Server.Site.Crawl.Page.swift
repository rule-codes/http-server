public import Byte
public import HTTP
public import HTTP_Server
public import HTTP_Site
public import RFC_9110

extension HTTP.Server.Site.Crawl {
    /// One answer the crawler fetched, with the tags of its HTML.
    public struct Page: Sendable {
        public let path: String

        public let response: IETF.RFC.`9110`.Message.Response<[Byte]>

        /// The HTML of a page; empty for any other answer.
        public let html: String

        public let tags: [Tag]

        let origin: String

        public init(path: String, origin: String, response: IETF.RFC.`9110`.Message.Response<[Byte]>) {
            self.path = path
            self.origin = origin
            self.response = response
            html = Self.isPage(response) ? Self.text(of: response) : ""
            tags = Tag.all(in: html)
        }

        public var status: IETF.RFC.`9110`.Status { response.status }

        public var type: IETF.RFC.`9110`.MediaType? {
            response.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.rawValue) }
        }

        public var isPage: Bool { Self.isPage(response) }

        public var isData: Bool { type.map { $0.type.lowercased() == "application" && $0.subtype.lowercased() == "json" } ?? false }

        /// An HTML page that answers 200 and that neither its header nor its robots meta element keeps out of an index.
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
                html[start.upperBound...].firstRange(of: "</title>").map { Page.decoded(String(html[start.upperBound..<$0.lowerBound])) }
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

        /// The paths of the page's JSON copies.
        public var data: [String] {
            tags.filter { $0.name == "link" && $0["rel"] == "alternate" && $0["type"] == "application/json" }
                .compactMap { $0["href"] }.map { HTTP.Server.Site.Crawl.path($0, origin: origin) }
        }

        public var headings: Int { tags.filter { $0.name == "h1" }.count }

        public var links: [(path: String, rel: String?)] {
            tags.filter { $0.name == "a" }.compactMap { tag in tag["href"].map { (HTTP.Server.Site.Crawl.path($0, origin: origin), tag["rel"]) } }
        }

        /// The words a reader sees: the body without its styles and scripts, its tags and its repeated white space.
        public var text: String {
            var body = html.firstRange(of: "<body").map { String(html[$0.lowerBound...]) } ?? html
            for name in ["style", "script"] {
                while let open = body.firstRange(of: "<\(name)"), let close = body[open.upperBound...].firstRange(of: "</\(name)>") {
                    body.removeSubrange(open.lowerBound..<close.upperBound)
                }
            }
            return Page.decoded(body.replacing(/<[^>]*>/, with: " ")).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        /// The bytes of the page without its inline stylesheets.
        public var weight: Int {
            var rest = html
            while let open = rest.firstRange(of: "<style>"), let close = rest[open.upperBound...].firstRange(of: "</style>") {
                rest.removeSubrange(open.lowerBound..<close.upperBound)
            }
            return rest.utf8.count
        }

        static func isPage(_ response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> Bool {
            response.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.rawValue) }
                .map { $0.type.lowercased() == "text" && $0.subtype.lowercased() == "html" } ?? false
        }

        static func text(of response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> String {
            String(decoding: (response.content ?? []).map(\.bitPattern), as: UTF8.self)
        }

        /// Text with the five entities a page writes for markup characters decoded.
        public static func decoded(_ text: String) -> String {
            text.replacing("&lt;", with: "<").replacing("&gt;", with: ">").replacing("&quot;", with: "\"")
                .replacing("&#39;", with: "'").replacing("&apos;", with: "'").replacing("&amp;", with: "&")
        }
    }

    /// A start tag and its attributes, names lowercased and values decoded.
    public struct Tag: Sendable {
        public let name: String

        public let attributes: [String: String]

        public subscript(name: String) -> String? { attributes[name] }

        public static func all(in html: String) -> [Tag] {
            html.matches(of: /<([a-zA-Z][a-zA-Z0-9]*)((?:\s+[^\s=>\/]+(?:="[^"]*")?)*)\s*\/?>/).map { match in
                var attributes: [String: String] = [:]
                for pair in String(match.2).matches(of: /([^\s=>\/]+)(?:="([^"]*)")?/) {
                    attributes[String(pair.1).lowercased()] = pair.2.map { Page.decoded(String($0)) } ?? ""
                }
                return Tag(name: String(match.1).lowercased(), attributes: attributes)
            }
        }
    }
}
