public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Assets: Sendable {
        public let assets: [String: Asset]

        public let fingerprints: [Fingerprint]

        public init(_ assets: [Asset], fingerprints: [Fingerprint] = []) {
            var table: [String: Asset] = [:]
            for asset in assets where table[asset.path] == nil {
                table[asset.path] = asset
            }
            self.assets = table
            self.fingerprints = fingerprints
        }
    }
}

extension HTTP.Server.Assets {
    // swift-linter:disable:next raw concept
    // REASON: a URL's path on the site, written with / and not a file path
    public func answer(_ path: String) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        if let asset = assets[path] {
            var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, type: asset.type, content: asset.content)
            if asset.lasting { answer.last() }
            return answer
        }
        guard fingerprints.contains(where: { $0.contains(path) }) else { return nil }
        return IETF.RFC.`9110`.Message.Response<[Byte]>(text: "Not found\n", status: .notFound)
    }
}

extension HTTP.Server.Assets {
    public func answer<Content>(_ request: IETF.RFC.`9110`.Message.Request<Content>) -> IETF.RFC.`9110`.Message.Response<[Byte]>? {
        guard request.method == .get || request.method == .head, let path = request.target.path else { return nil }
        return answer(path.description)
    }
}
