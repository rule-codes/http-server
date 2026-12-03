public import HTTP
public import HTTP_Server

extension HTTP.Server.Crawl {
    /// A start tag and its attributes, names lowercased and values decoded.
    public struct Tag: Sendable {
        public let name: String

        public let attributes: [String: String]
    }
}

extension HTTP.Server.Crawl.Tag {
    public subscript(name: String) -> String? { attributes[name] }

    public static func all(in html: String) -> [Self] {
        html.matches(of: /<([a-zA-Z][a-zA-Z0-9]*)((?:\s+[^\s=>\/]+(?:="[^"]*")?)*)\s*\/?>/).map { match in
            var attributes: [String: String] = [:]
            for pair in String(match.2).matches(of: /([^\s=>\/]+)(?:="([^"]*)")?/) {
                attributes[String(pair.1).lowercased()] = pair.2.map { HTTP.Server.Crawl.Page.decoded(String($0)) } ?? ""
            }
            return Self(name: String(match.1).lowercased(), attributes: attributes)
        }
    }
}
