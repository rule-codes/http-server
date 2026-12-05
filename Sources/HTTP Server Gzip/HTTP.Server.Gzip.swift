import Byte
import IETF_RFC_1951
import ISO_21320

/// Gzip (RFC 1952) over the fleet's own deflate (RFC 1951) at its best level, for the primary target's delivery.
/// It needs no system zlib, which a Windows machine does not have.
package enum Gzip {}

extension Gzip {

    package static func compressed(_ bytes: [UInt8]) -> [UInt8] {
        let input = [Byte](bitPatterns: bytes)
        // Magic, deflate, no flags, no time, best compression, unknown system.
        var output: [UInt8] = [0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 2, 255]
        output += IETF.RFC.`1951`.compress(input, level: .best).map(\.bitPattern)
        for value in [ISO.`21320`.CRC.`32`.checksum(input), UInt32(truncatingIfNeeded: bytes.count)] {
            output += stride(from: 0, to: 32, by: 8).map { UInt8(truncatingIfNeeded: value >> UInt32($0)) }
        }
        return output
    }
}
