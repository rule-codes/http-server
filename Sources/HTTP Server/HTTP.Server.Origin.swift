public import HTTP
public import IETF_RFC_9110

extension HTTP.Server {
    public enum Origin {}
}

extension HTTP.Server.Origin {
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

    static func origin(of url: String) -> String? {
        guard let schemeRange = url.firstRange(of: "://") else { return nil }
        let afterScheme = url[schemeRange.upperBound...]
        if let slash = afterScheme.firstIndex(of: "/") {
            return String(url[..<slash])
        }
        return url
    }
}
