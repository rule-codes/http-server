public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    /// A fixed file the site serves at one path: a stylesheet, an icon, a picture.
    public struct Asset: Sendable {
        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public let path: String

        public let type: IETF.RFC.`9110`.MediaType

        public let content: [Byte]

        /// True when the path names the content, as a fingerprint does: the answer is then kept for a year.
        public let lasting: Bool

        // swift-linter:disable:next raw concept
        // REASON: a URL's path on the site, written with / and not a file path
        public init(path: String, type: IETF.RFC.`9110`.MediaType, content: [Byte], lasting: Bool = false) {
            self.path = path
            self.type = type
            self.content = content
            self.lasting = lasting
        }
    }
}

extension HTTP.Server.Asset {
    /// A lasting asset whose path embeds a fingerprint of `content` between `fingerprint.prefix` and
    /// `fingerprint.suffix`.
    public static func fingerprinted(
        _ fingerprint: HTTP.Server.Fingerprint,
        type: IETF.RFC.`9110`.MediaType,
        content: [Byte]
    ) -> Self {
        let tag = HTTP.Server.Delivery.tag(content)
        return .init(
            path: fingerprint.prefix + tag.value + fingerprint.suffix,
            type: type,
            content: content,
            lasting: true
        )
    }
}
