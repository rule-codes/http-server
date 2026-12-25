#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Switch {
        enum Run: Sendable {
            case socket(@Sendable (consuming Connection, Stop) async -> Bool)
            case any(any Conversation)
        }
    }
#endif
