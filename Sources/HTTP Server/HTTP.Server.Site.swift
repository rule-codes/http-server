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
        var headers = self.headers
        headers.remove(.cacheControl)
        headers.append(HTTP.Server.unstored)
        return Self(
            status: status,
            reason: reason,
            headers: headers,
            content: content,
            trailers: trailers
        )
    }

    public func noIndex() -> Self {
        var headers = self.headers
        headers.remove(HTTP.Server.robots)
        headers.append(HTTP.Server.unindexed)
        return Self(
            status: status,
            reason: reason,
            headers: headers,
            content: content,
            trailers: trailers
        )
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
            let text = String(decoding: bytes.map(\.bitPattern), as: UTF8.self)
            guard !text.isEmpty else { return [] }
            return text.split(separator: "&", omittingEmptySubsequences: true).map { pair in
                if let eq = pair.firstIndex(of: "=") {
                    let key = decodeComponent(pair[..<eq])
                    let value = decodeComponent(pair[pair.index(after: eq)...])
                    return (key, value)
                }
                return (decodeComponent(pair), "")
            }
        }

        public static func fields(from bytes: [Byte]) -> [String: String] {
            var result: [String: String] = [:]
            for pair in pairs(from: bytes) {
                result[pair.name] = pair.value
            }
            return result
        }

        private static func decodeComponent(_ raw: Substring) -> String {
            var bytes: [UInt8] = []
            bytes.reserveCapacity(raw.utf8.count)
            let utf8 = Array(raw.utf8)
            var index = 0
            while index < utf8.count {
                let byte = utf8[index]
                if byte == UInt8(ascii: "+") {
                    bytes.append(UInt8(ascii: " "))
                    index += 1
                } else if byte == UInt8(ascii: "%"), index + 2 < utf8.count,
                    let hi = hexValue(utf8[index + 1]),
                    let lo = hexValue(utf8[index + 2])
                {
                    bytes.append((hi << 4) | lo)
                    index += 3
                } else {
                    bytes.append(byte)
                    index += 1
                }
            }
            return String(decoding: bytes, as: UTF8.self)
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
