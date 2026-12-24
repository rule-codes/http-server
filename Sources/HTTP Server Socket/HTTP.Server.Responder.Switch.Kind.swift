#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder.Switch {
        enum Kind: Sendable {
            case upgrade(String)
            case tunnel
        }
    }

    extension HTTP.Server.Responder.Switch.Kind {
        func refusal(
            method: IETF.RFC.`9110`.Method,
            headers: IETF.RFC.`9110`.Message.Headers
        ) -> HTTP.Server.Responder.Switch.Refusal? {
            switch self {
            case .tunnel:
                return method == .connect ? nil : .notConnect(method: method)

            case .upgrade(let name):
                let wanted = name.lowercased()
                let offered =
                    method != .connect
                    && HTTP.Server.Responder.tokens(headers[.connection]).contains("upgrade")
                    && HTTP.Server.Responder.tokens(headers[.upgrade]).contains(wanted)
                return offered ? nil : .notOffered(protocol: name)
            }
        }

        var status: IETF.RFC.`9110`.Status {
            switch self {
            case .upgrade: .switchingProtocols
            case .tunnel: .ok
            }
        }

        var fields: [IETF.RFC.`9110`.Field] {
            switch self {
            case .tunnel:
                []

            case .upgrade(let name):
                [
                    IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "Upgrade")),
                    IETF.RFC.`9110`.Field(name: .upgrade, value: IETF.RFC.`9110`.Field.Value(unchecked: name)),
                ]
            }
        }
    }
#endif
