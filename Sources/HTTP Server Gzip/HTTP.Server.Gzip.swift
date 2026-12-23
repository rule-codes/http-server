import Byte
import CRC
import IETF_RFC_1951

package enum Gzip {}

extension Gzip {

    package static func compressed(_ bytes: [UInt8]) -> [UInt8] {
        let input = [Byte](bitPatterns: bytes)
        var output: [UInt8] = [0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 2, 255]
        output += IETF.RFC.`1951`.compress(input, level: .best).map(\.bitPattern)
        for value in [CRC<UInt32>.checksum(input, .v42), UInt32(truncatingIfNeeded: bytes.count)] {
            output += stride(from: 0, to: 32, by: 8).map { UInt8(truncatingIfNeeded: value >> UInt32($0)) }
        }
        return output
    }
}
