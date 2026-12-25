#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket

    struct Certificate: Equatable {
        let name: String
    }

    extension Certificate {
        static func line(_ facts: HTTP.Server.Responder.Facts) -> String {
            let name = facts.below(as: Certificate.self)?.name ?? "nobody"
            return "\(name) over \(facts.version.major).\(facts.version.minor)."
        }
    }
#endif
