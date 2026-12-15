import Byte
public import HTTP
import HTTP_Server_Gzip
import IETF_RFC_9110
import IETF_RFC_9111
import Synchronization

extension HTTP.Server {
    public enum Delivery {}
}

extension HTTP.Server.Delivery {

    public static let smallest = 1024

    public static let capacity = 256

    public static func tag(_ bytes: [Byte]) -> IETF.RFC.`9110`.Representation.Validator.EntityTag {
        var hash: Swift.UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes {
            hash ^= Swift.UInt64(byte.bitPattern)
            hash &*= 0x0000_0100_0000_01b3
        }
        let hex = Swift.String(hash, radix: 16, uppercase: false)
        return .init(
            value: Swift.String(repeating: "0", count: Swift.max(0, 16 - hex.count)) + hex,
            isWeak: false
        )
    }
}

extension HTTP.Server.Delivery {

    // swift-linter:disable:next lock without reason
    // REASON: caches gzipped response bodies, read on the synchronous per-response compression path and by a synchronous initializer, which would pay a hop per response.
    static let kept = Mutex<[String: [Byte]]>([:])

    static func gzipped(_ body: [Byte], tag: String) -> [Byte] {
        if let kept = kept.withLock({ $0[tag] }) { return kept }
        let compressed = [Byte](bitPatterns: Gzip.compressed(body.map(\.bitPattern)))
        kept.withLock { kept in
            if kept.count >= capacity { kept.removeAll(keepingCapacity: true) }
            kept[tag] = compressed
        }
        return compressed
    }
}
