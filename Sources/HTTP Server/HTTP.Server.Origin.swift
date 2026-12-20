public import HTTP
public import IETF_RFC_3986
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
        if let referer = request.headers[.referer].first?.description {
            do throws(IETF.RFC.`3986`.Error) {
                if let extracted = Self.origin(of: try IETF.RFC.`3986`.URI(referer)) {
                    return allowed.contains(extracted)
                }
            } catch {
                return false
            }
        }
        return false
    }

    static func origin(of uri: IETF.RFC.`3986`.URI) -> String? {
        uri.base?.value
    }
}
