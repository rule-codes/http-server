#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_3986
    import IETF_RFC_9112

    extension HTTP.Server.Responder {
        static func host(of target: IETF.RFC.`9112`.Request.Target) -> Swift.String? {
            guard case .absolute(let resource) = target, resource.scheme != nil, let authority = resource.authority else { return nil }
            return text(of: authority)
        }

        static func text(of authority: IETF.RFC.`3986`.URI.Authority) -> Swift.String {
            var bytes: [Byte] = []
            IETF.RFC.`3986`.URI.Authority.serialize(IETF.RFC.`3986`.URI.Authority(host: authority.host, port: authority.port), into: &bytes)
            return Swift.String(decoding: bytes.lazy.map(\.bitPattern), as: UTF8.self)
        }
    }
#endif
