public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public enum Negotiation {}
}

extension HTTP.Server.Negotiation {
    public static func prefers<Content>(
        json request: IETF.RFC.`9110`.Message.Request<Content>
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
