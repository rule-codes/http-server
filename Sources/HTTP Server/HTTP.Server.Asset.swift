public import Byte
public import HTTP
public import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Asset: Sendable {
        public let path: IETF.RFC.`3986`.URI.Path

        public let type: IETF.RFC.`9110`.MediaType

        public let content: [Byte]

        public let lasting: Bool

        public init(path: IETF.RFC.`3986`.URI.Path, type: IETF.RFC.`9110`.MediaType, content: [Byte], lasting: Bool = false) {
            self.path = path
            self.type = type
            self.content = content
            self.lasting = lasting
        }
    }
}

extension HTTP.Server.Asset {
    public static func fingerprinted(
        _ fingerprint: HTTP.Server.Fingerprint,
        type: IETF.RFC.`9110`.MediaType,
        content: [Byte]
    ) throws(IETF.RFC.`3986`.URI.Path.Error) -> Self {
        let tag = HTTP.Server.Delivery.tag(content)
        return .init(
            path: try IETF.RFC.`3986`.URI.Path(fingerprint.prefix + tag.value + fingerprint.suffix),
            type: type,
            content: content,
            lasting: true
        )
    }
}

extension HTTP.Server.Asset: Swift.Equatable {}
extension HTTP.Server.Asset: Swift.Hashable {}
