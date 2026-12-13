public import Byte
public import HTTP

extension HTTP.Server {
    public enum Form {}
}

extension HTTP.Server.Form {
    public static func pairs(from bytes: [Byte]) -> [(name: String, value: String)] {
        var pairs: [(name: String, value: String)] = []
        walk(bytes) { pairs.append(($0, $1)) }
        return pairs
    }

    public static func fields(from bytes: [Byte]) -> [String: String] {
        var result: [String: String] = [:]
        walk(bytes) { result[$0] = $1 }
        return result
    }

    private static func walk(_ bytes: [Byte], _ body: (String, String) -> Void) {
        var start = bytes.startIndex
        while start < bytes.endIndex {
            let end = bytes[start...].firstIndex { $0.bitPattern == UInt8(ascii: "&") } ?? bytes.endIndex
            if start < end {
                let pair = bytes[start..<end]
                if let equals = pair.firstIndex(where: { $0.bitPattern == UInt8(ascii: "=") }) {
                    body(decoded(pair[..<equals]), decoded(pair[(equals + 1)...]))
                } else {
                    body(decoded(pair), "")
                }
            }
            start = end + 1
        }
    }

    private static func decoded(_ raw: ArraySlice<Byte>) -> String {
        String(unsafeUninitializedCapacity: raw.count) { buffer in
            var written = 0
            var index = raw.startIndex
            while index < raw.endIndex {
                let byte = raw[index].bitPattern
                if byte == UInt8(ascii: "+") {
                    unsafe buffer[written] = UInt8(ascii: " ")
                    index += 1
                } else if byte == UInt8(ascii: "%"), index + 2 < raw.endIndex,
                    let hi = hexValue(raw[index + 1].bitPattern),
                    let lo = hexValue(raw[index + 2].bitPattern)
                {
                    unsafe buffer[written] = (hi << 4) | lo
                    index += 3
                } else {
                    unsafe buffer[written] = byte
                    index += 1
                }
                written += 1
            }
            return written
        }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
