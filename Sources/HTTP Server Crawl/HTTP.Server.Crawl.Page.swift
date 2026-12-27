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
        Self.halves(of: Substring(html), around: "<title>")
            .flatMap { Self.halves(of: $0.after, around: "</title>") }
            .map { Self.decoded(String($0.before)) }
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
        let page = Substring(html)
        var rest = Self.halves(of: page, around: "<body").map { page.dropFirst($0.before.count) } ?? page
        var text = String()
        text.reserveCapacity(rest.utf8.count)
        while let open = Self.halves(of: rest, around: "<"), let (after, mark) = Self.closed(open.after) {
            text += open.before
            text += mark
            rest = after
        }
        text += rest
        return Self.decoded(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public var weight: Int {
        var weight = 0
        var rest = Substring(html)
        while let open = Self.halves(of: rest, around: "<style>"), let close = Self.halves(of: open.after, around: "</style>") {
            weight &+= open.before.utf8.count
            rest = close.after
        }
        return weight &+ rest.utf8.count
    }

    static func isPage(_ response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> Bool {
        response.headers.first(.contentType).flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
            .map(IETF.RFC.`9110`.MediaRange(.html).contains) ?? false
    }

    static func text(of response: IETF.RFC.`9110`.Message.Response<[Byte]>) -> String {
        String(decoding: (response.content ?? []).map(\.bitPattern), as: UTF8.self)
    }

    static func halves(of text: Substring, around marker: String) -> (before: Substring, after: Substring)? {
        var rest = text
        while let first = marker.first, let found = rest.firstIndex(of: first) {
            let tail = rest[found...]
            if tail.starts(with: marker) { return (text[..<found], tail.dropFirst(marker.count)) }
            rest = tail.dropFirst()
        }
        return nil
    }

    private static func closed(_ tag: Substring) -> (after: Substring, mark: String)? {
        if tag.hasPrefix("style"), let style = halves(of: tag, around: "</style>") { return (style.after, "") }
        if tag.hasPrefix("script"), let script = halves(of: tag, around: "</script>") { return (script.after, "") }
        return halves(of: tag, around: ">").map { ($0.after, " ") }
    }

    public static func decoded(_ text: String) -> String {
        guard text.utf8.contains(UInt8(ascii: "&")) else { return text }
        var decoded = String()
        decoded.reserveCapacity(text.utf8.count)
        var rest = Substring(text)
        while !rest.isEmpty {
            decoded += rest.prefix { $0 != "&" }
            rest = rest.drop { $0 != "&" }
            if let (character, after) = entity(rest) {
                decoded.append(character)
                rest = after
            }
        }
        return decoded
    }

    private static func entity(_ rest: Substring) -> (Character, Substring)? {
        if rest.hasPrefix("&lt;") { return ("<", rest.dropFirst(4)) }
        if rest.hasPrefix("&gt;") { return (">", rest.dropFirst(4)) }
        if rest.hasPrefix("&quot;") { return ("\"", rest.dropFirst(6)) }
        if rest.hasPrefix("&#39;") { return ("'", rest.dropFirst(5)) }
        if rest.hasPrefix("&apos;") { return ("'", rest.dropFirst(6)) }
        if rest.hasPrefix("&amp;") { return ("&", rest.dropFirst(5)) }
        return rest.first.map { ($0, rest.dropFirst()) }
    }
}

extension HTTP.Server.Crawl.Page: Swift.Equatable {}
extension HTTP.Server.Crawl.Page: Swift.Hashable {}
