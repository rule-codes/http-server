public import HTTP_Server

extension HTTP.Server.Crawl {
    public struct Tag: Sendable {
        public let name: String

        public let attributes: [String: String]
    }
}

extension HTTP.Server.Crawl.Tag {
    public subscript(name: String) -> String? { attributes[name] }

    public static func all(in html: String) -> [Self] {
        var tags: [Self] = []
        var index = html.startIndex
        while let open = html[index...].firstIndex(of: "<") {
            index = html.index(after: open)
            var rest = html[index...]
            guard let tag = Self(reading: &rest) else { continue }
            tags.append(tag)
            index = rest.startIndex
        }
        return tags
    }

    private init?(reading rest: inout Substring) {
        guard let first = rest.first, first.isASCII, first.isLetter else { return nil }
        let name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }
        rest = rest[name.endIndex...]
        var attributes: [String: String] = [:]
        while let space = rest.first, space.isWhitespace {
            let after = rest.drop { $0.isWhitespace }
            let key = after.prefix { !$0.isWhitespace && $0 != "=" && $0 != ">" && $0 != "/" }
            guard !key.isEmpty else { break }
            rest = after[key.endIndex...]
            var value = ""
            if rest.hasPrefix("=\"") {
                let quoted = rest.dropFirst(2)
                if let close = quoted.firstIndex(of: "\"") {
                    value = HTTP.Server.Crawl.Page.decoded(String(quoted[..<close]))
                    rest = quoted[quoted.index(after: close)...]
                }
            }
            attributes[key.lowercased()] = value
        }
        rest = rest.drop { $0.isWhitespace }
        if rest.first == "/" { rest = rest.dropFirst() }
        guard rest.first == ">" else { return nil }
        rest = rest.dropFirst()
        self.init(name: name.lowercased(), attributes: attributes)
    }
}

extension HTTP.Server.Crawl.Tag: Swift.Equatable {}
extension HTTP.Server.Crawl.Tag: Swift.Hashable {}
