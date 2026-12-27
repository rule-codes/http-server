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
        var left = html.drop { $0 != "<" }.dropFirst()
        while !left.isEmpty {
            var rest = left
            if let tag = Self(reading: &rest) {
                tags.append(tag)
                left = rest
            }
            left = left.drop { $0 != "<" }.dropFirst()
        }
        return tags
    }

    private init?(reading rest: inout Substring) {
        guard let first = rest.first, first.isASCII, first.isLetter else { return nil }
        let name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }
        rest = rest.drop { $0.isASCII && ($0.isLetter || $0.isNumber) }
        var attributes: [String: String] = [:]
        while let space = rest.first, space.isWhitespace {
            let after = rest.drop { $0.isWhitespace }
            let key = after.prefix { !$0.isWhitespace && $0 != "=" && $0 != ">" && $0 != "/" }
            guard !key.isEmpty else { break }
            rest = after.drop { !$0.isWhitespace && $0 != "=" && $0 != ">" && $0 != "/" }
            var value = ""
            if rest.hasPrefix("=\"") {
                if let quoted = HTTP.Server.Crawl.Page.halves(of: rest.dropFirst(2), around: "\"") {
                    value = HTTP.Server.Crawl.Page.decoded(String(quoted.before))
                    rest = quoted.after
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
