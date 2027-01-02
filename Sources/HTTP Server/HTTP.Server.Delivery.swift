import Byte
import Cardinal
public import HTTP
import IETF_RFC_1952
import IETF_RFC_9110
import IETF_RFC_9111
import IETF_RFC_9923
import Synchronization

extension HTTP.Server {
    public enum Delivery {}
}

extension HTTP.Server.Delivery {

    public static let smallest = 1024

    public static let capacity = 256

    public static func tag(_ bytes: [Byte]) -> IETF.RFC.`9110`.Representation.Validator.EntityTag {
        let hash = IETF.RFC.`9923`.`FNV-1a`<Swift.UInt64>.hash(bytes.lazy.map({ $0.bitPattern }))
        let hex = Swift.String(hash, radix: 16, uppercase: false)
        return .init(
            value: Swift.String(repeating: "0", count: Swift.max(0, 16 - hex.count)) + hex,
            isWeak: false
        )
    }
}

extension HTTP.Server.Delivery {

    // SAFETY: caches gzipped response bodies, read on the synchronous per-response compression path and by a synchronous initializer, which would pay a hop per response.
    static let kept = Mutex<[String: [Byte]]>([:])

    static func gzipped(_ body: [Byte], tag: String) -> [Byte] {
        if let kept = kept.withLock({ $0[tag] }) { return kept }
        let compressed = IETF.RFC.`1952`.compress(body, level: .best)
        kept.withLock { kept in
            if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
            kept[tag] = compressed
        }
        return compressed
    }
}

extension HTTP.Server.Delivery {
    static func selection<Asked>(
        of request: IETF.RFC.`9110`.Message.Request<Asked>,
        from status: IETF.RFC.`9110`.Status,
        length: Int
    ) -> IETF.RFC.`9110`.Range.Content? {
        guard status == .ok, let field = request.headers.first(.range), let range = IETF.RFC.`9110`.Range(field) else { return nil }
        switch range.answer(method: request.method, length: Cardinal(UInt(length)), policy: .init()) {
        case .ignore: return nil
        case .partial(let parts): return parts.count == 1 ? parts.first : nil
        case .unsatisfiable(let content): return content
        }
    }
}
