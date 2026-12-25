public import HTTP_Server
import IANA_Media_Types

extension HTTP.Server.Crawl {
    public struct Page: Sendable {
        public let path: IETF.RFC.`9110`.Target

        public let response: IETF.RFC.`9110`.Message.Response<[Byte]>

        public let html: String

        public let tags: [Tag]

        let origin: String

        public init(path: IETF.RFC.`9110`.Target, origin: String, response: IETF.RFC.`9110`.Message.Response<[Byte]>) {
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
        response.headers.first(.contentType).flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
    }

    public var isPage: Bool { Self.isPage(response) }

    public var isData: Bool { type.map(IETF.RFC.`9110`.MediaRange(.json).contains) ?? false }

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
        Self.range(of: "<title>", in: Substring(html)).flatMap { start in
            Self.range(of: "</title>", in: html[start.upperBound...]).map { Self.decoded(String(html[start.upperBound..<$0.lowerBound])) }
        }
    }

    public var description: String? { meta("description").first }

    public var canonicals: [String] {
        tags.filter { $0.name == "link" && $0["rel"] == "canonical" }.compactMap { $0["href"] }
    }

    public var alternates: [(language: String, address: String)] {
        tags.filter { $0.name == "link" && $0["rel"] == "alternate" }
            .compactMap { tag in tag["hreflang"].map { (language: $0, address: tag["href"] ?? "") } }
    }

    public var data: [IETF.RFC.`9110`.Target] {
        tags.filter { $0.name == "link" && $0["rel"] == "alternate" && $0["type"] == "application/json" }
            .compactMap { $0["href"] }.map { HTTP.Server.Crawl.path($0, origin: origin) }
    }

    public var headings: Int { tags.count { $0.name == "h1" } }

    public var links: [(path: IETF.RFC.`9110`.Target, rel: String?)] {
        tags.filter { $0.name == "a" }.compactMap { tag in tag["href"].map { (HTTP.Server.Crawl.path($0, origin: origin), tag["rel"]) } }
    }

    public var text: String {
        var body = Self.range(of: "<body", in: Substring(html)).map { String(html[$0.lowerBound...]) } ?? html
        for (start, end) in [("<style", "</style>"), ("<script", "</script>")] {
            while let open = Self.range(of: start, in: Substring(body)), let close = Self.range(of: end, in: body[open.upperBound...]) {
                body.removeSubrange(open.lowerBound..<close.upperBound)
            }
        }
        return Self.decoded(Self.untagged(body)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public var weight: Int {
        var weight = html.utf8.count
        var rest = Substring(html)
        while let open = Self.range(of: "<style>", in: rest), let close = Self.range(of: "</style>", in: rest[open.upperBound...]) {
            weight -= rest[open.lowerBound..<close.upperBound].utf8.count
            rest = rest[close.upperBound...]
        }
        return weight
    }

    static func isPage(_ response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> Bool {
        response.headers.first(.contentType).flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
            .map(IETF.RFC.`9110`.MediaRange(.html).contains) ?? false
    }

    static func text(of response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> String {
        String(decoding: (response.content ?? []).map(\.bitPattern), as: UTF8.self)
    }

    private static func range(of marker: String, in text: Substring) -> Range<String.Index>? {
        var start = text.startIndex
        while start < text.endIndex {
            if text[start...].starts(with: marker) { return start..<text.index(start, offsetBy: marker.count) }
            text.formIndex(after: &start)
        }
        return nil
    }

    private static func untagged(_ html: String) -> String {
        var untagged = String()
        untagged.reserveCapacity(html.utf8.count)
        var rest = Substring(html)
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            untagged += rest[..<open]
            untagged += " "
            rest = rest[rest.index(after: close)...]
        }
        untagged += rest
        return untagged
    }

    public static func decoded(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        var decoded = String()
        decoded.reserveCapacity(text.utf8.count)
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            decoded += rest[..<start]
            rest = rest[start...]
            let (character, length) = entity(rest)
            decoded.append(character)
            rest = rest.dropFirst(length)
        }
        decoded += rest
        return decoded
    }

    private static func entity(_ rest: Substring) -> (Character, Int) {
        if rest.hasPrefix("&lt;") { return ("<", 4) }
        if rest.hasPrefix("&gt;") { return (">", 4) }
        if rest.hasPrefix("&quot;") { return ("\"", 6) }
        if rest.hasPrefix("&#39;") { return ("'", 5) }
        if rest.hasPrefix("&apos;") { return ("'", 6) }
        if rest.hasPrefix("&amp;") { return ("&", 5) }
        return ("&", 1)
    }
}

extension HTTP.Server.Crawl.Page: Swift.Equatable {}
extension HTTP.Server.Crawl.Page: Swift.Hashable {}
