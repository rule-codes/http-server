#if Socket && !os(Windows)
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        static func refusal(of head: IETF.RFC.`9112`.Request.Head) -> IETF.RFC.`9110`.Status? {
            guard hasAcceptableHost(head) else { return .badRequest }
            let codings = tokens(head.headers[.transferEncoding]).filter { !$0.isEmpty }
            return codings.isEmpty || codings == ["chunked"] ? nil : .notImplemented
        }

        static func refusal(of failure: Messages.Failure) -> IETF.RFC.`9110`.Status? {
            switch failure {
            case .below: nil
            case .message(.message(.headSectionTooLong(IETF.RFC.`9112`.Message.Limits.default.startLine))): .uriTooLong
            case .limit, .message: .badRequest
            }
        }

        func refuse(_ status: IETF.RFC.`9110`.Status, _ messages: consuming Messages, _ writer: consuming Socket.Writer) async {
            var writer = writer
            if let bytes = Self.bytes(of: Self.empty(status), answering: .get, closing: true, keeping: false) {
                do throws(Clock.Interruption<Socket.Failure>) {
                    try await write(bytes, to: &writer)
                } catch {}
            }
            await writer.close()
            await linger(messages.surrender())
        }
    }
#endif
