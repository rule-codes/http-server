public import Byte
public import HTTP
public import IETF_RFC_9110

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {
    /// An HTML response with `Content-Type: text/html; charset=utf-8`.
    public init(html: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            type: IETF.RFC.`9110`.MediaType("text", "html", parameters: ["charset": "utf-8"]),
            content: [Byte](utf8: html)
        )
    }

    /// A JSON response with `Content-Type: application/json; charset=utf-8`.
    public init(json: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(
            status: status,
            type: IETF.RFC.`9110`.MediaType("application", "json", parameters: ["charset": "utf-8"]),
            content: [Byte](utf8: json)
        )
    }

    /// Returns a copy with `Cache-Control: no-store`.
    public func noStore() -> Self {
        var headers = self.headers
        headers.remove(.cacheControl)
        headers.append(
            IETF.RFC.`9110`.Field(
                name: .cacheControl,
                value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store")
            )
        )
        return Self(
            status: status,
            reason: reason,
            headers: headers,
            content: content,
            trailers: trailers
        )
    }

    /// Returns a copy with `X-Robots-Tag: noindex`.
    public func noIndex() -> Self {
        var headers = self.headers
        let name = IETF.RFC.`9110`.Field.Name(unchecked: "X-Robots-Tag")
        headers.remove(name)
        headers.append(
            IETF.RFC.`9110`.Field(
                name: name,
                value: IETF.RFC.`9110`.Field.Value(unchecked: "noindex")
            )
        )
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
    /// CSRF `Origin` verification for state-changing requests.
    public enum Origin {
        /// Returns whether `request`'s `Origin` (or `Referer` origin) matches one of `allowed`.
        /// Safe methods (`GET`, `HEAD`, `OPTIONS`) always pass.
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

        /// Extracts `scheme://host[:port]` from a URL string.
        public static func origin(of url: String) -> String? {
            guard let schemeRange = url.firstRange(of: "://") else { return nil }
            let afterScheme = url[schemeRange.upperBound...]
            if let slash = afterScheme.firstIndex(of: "/") {
                return String(url[..<slash])
            }
            return url
        }
    }

    /// Content negotiation helpers for JSON vs HTML endpoints.
    public enum Negotiation {
        /// Returns `true` when the request's `Accept` header prefers `application/json` over `text/html`.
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

    /// `application/x-www-form-urlencoded` body decoding.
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
