public import Byte
public import HTTP
public import IETF_RFC_9110
import IETF_RFC_9111

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    public init(html: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            field: HTTP.Server.html,
            content: [Byte](utf8: html)
        )
    }

    public init(json: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            field: HTTP.Server.json,
            content: [Byte](utf8: json)
        )
    }

    public func noStore() -> Self {
        Self(
            status: status,
            reason: reason,
            headers: replacing(.cacheControl, with: HTTP.Server.unstored),
            content: content,
            trailers: trailers
        )
    }

    public func noIndex() -> Self {
        Self(
            status: status,
            reason: reason,
            headers: replacing(HTTP.Server.robots, with: HTTP.Server.unindexed),
            content: content,
            trailers: trailers
        )
    }
}

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    func replacing(_ name: IETF.RFC.`9110`.Field.Name, with field: IETF.RFC.`9110`.Field) -> IETF.RFC.`9110`.Message.Headers {
        var fields: [IETF.RFC.`9110`.Field] = []
        fields.reserveCapacity(headers.count + 1)
        for kept in headers where kept.name != name {
            fields.append(kept)
        }
        fields.append(field)
        return IETF.RFC.`9110`.Message.Headers(fields)
    }
}

extension HTTP.Server {
    public enum Origin {
        public static func isAllowed<Content>(
            _ request: IETF.RFC.`9110`.Message.Request<Content>,
            allowed: Set<String>
        ) -> Bool {
            switch request.method {
            case .get, .head, .options:
                return true

            default:
                break
            }
            let originName = IETF.RFC.`9110`.Field.Name(unchecked: "Origin")
            if let origin = request.headers[originName].first?.description {
                return allowed.contains(origin)
            }
            if let referer = request.headers[.referer].first?.description,
                let extracted = Self.origin(of: referer)
            {
                return allowed.contains(extracted)
            }
            return false
        }

        public static func origin(of url: String) -> String? {
            guard let schemeRange = url.firstRange(of: "://") else { return nil }
            let afterScheme = url[schemeRange.upperBound...]
            if let slash = afterScheme.firstIndex(of: "/") {
                return String(url[..<slash])
            }
            return url
        }
    }

    public enum Negotiation {
        public static func prefersJSON<Content>(
            _ request: IETF.RFC.`9110`.Message.Request<Content>
        ) -> Bool {
            guard let accept = request.headers[.accept].first?.description else {
                return false
            }
            var jsonQuality: Double = -1
            var htmlQuality: Double = -1
            for part in accept.split(separator: ",") {
                let segments = part.split(separator: ";").map { segment -> Substring in
                    var s = segment
                    while let first = s.first, first == " " || first == "\t" { s = s.dropFirst() }
                    while let last = s.last, last == " " || last == "\t" { s = s.dropLast() }
                    return s
                }
                guard let media = segments.first?.lowercased() else { continue }
                var quality = 1.0
                for param in segments.dropFirst() where param.lowercased().hasPrefix("q=") {
                    if let parsed = Double(param.dropFirst(2)) {
                        quality = parsed
                    }
                }
                if media == "application/json" {
                    jsonQuality = max(jsonQuality, quality)
                } else if media == "text/html" {
                    htmlQuality = max(htmlQuality, quality)
                }
            }
            return jsonQuality > 0 && jsonQuality > htmlQuality
        }
    }

    public enum Form {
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
}

extension HTTP.Server {
    static let html = content(IETF.RFC.`9110`.MediaType("text", "html", parameters: ["charset": "utf-8"]))

    static let json = content(IETF.RFC.`9110`.MediaType("application", "json", parameters: ["charset": "utf-8"]))

    static let text = content(IETF.RFC.`9110`.MediaType("text", "plain", parameters: ["charset": "utf-8"]))

    static let unstored = IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store"))

    static let lasting = caching {
        $0.isPublic = true
        $0.maxAge = 31_536_000
        $0.immutable = true
    }

    static let personal = caching { $0.noStore = true }

    static func content(_ type: IETF.RFC.`9110`.MediaType) -> IETF.RFC.`9110`.Field {
        IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: type.value))
    }

    static func caching(_ control: IETF.RFC.`9110`.Cache.Control) -> IETF.RFC.`9110`.Field {
        var serialized: [Byte] = []
        IETF.RFC.`9110`.Cache.Control.coder.serialize(control, into: &serialized)
        return IETF.RFC.`9110`.Field(
            name: .cacheControl,
            value: IETF.RFC.`9110`.Field.Value(unchecked: String(decoding: serialized.map(\.bitPattern), as: UTF8.self))
        )
    }

    private static func caching(_ set: (inout IETF.RFC.`9110`.Cache.Control) -> Void) -> IETF.RFC.`9110`.Field {
        var control = IETF.RFC.`9110`.Cache.Control()
        set(&control)
        return caching(control)
    }
}
