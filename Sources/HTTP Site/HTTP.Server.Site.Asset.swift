public import Byte
public import HTTP
import HTTP_Delivery
public import HTTP_Server
public import RFC_9110

extension HTTP.Server.Site {
    /// A fixed file the site serves at one path: a stylesheet, an icon, a picture.
    public struct Asset: Sendable {
        public let path: String

        public let type: IETF.RFC.`9110`.MediaType

        public let content: [Byte]

        /// True when the path names the content, as a fingerprint does: the answer is then kept for a year.
        public let lasting: Bool

        public init(path: String, type: IETF.RFC.`9110`.MediaType, content: [Byte], lasting: Bool = false) {
            self.path = path
            self.type = type
            self.content = content
            self.lasting = lasting
        }
    }

    /// The paths of one asset whose name holds a fingerprint, such as `/style.` and `.css`: a path of that shape
    /// that is not the current one is an old fingerprint and answers 404, so it is never kept as the new content.
    public struct Family: Sendable, Hashable {
        public let prefix: String

        public let suffix: String

        public init(prefix: String, suffix: String) {
            self.prefix = prefix
            self.suffix = suffix
        }

        public func contains(_ path: String) -> Bool {
            path.hasPrefix(prefix) && path.hasSuffix(suffix) && path.count >= prefix.count + suffix.count
        }
    }

    /// A site's fixed files, answered by path.
    public struct Assets: Sendable {
        public let assets: [String: Asset]

        public let families: [Family]

        public init(_ assets: [Asset], families: [Family] = []) {
            var table: [String: Asset] = [:]
            for asset in assets where table[asset.path] == nil {
                table[asset.path] = asset
            }
            self.assets = table
            self.families = families
        }

        /// The asset's answer, 404 for a stale fingerprint, or nil when the path is no asset's.
        public func answer(_ path: String) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
            if let asset = assets[path] {
                var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, type: asset.type, content: asset.content)
                if asset.lasting { answer.last() }
                return answer
            }
            guard families.contains(where: { $0.contains(path) }) else { return nil }
            return IETF.RFC.`9110`.Message.Response<[Byte]>(text: "Not found\n", status: .notFound)
        }
    }
}
