#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Stream

    extension HTTP.Server.Responder {
        static func refusal(of head: IETF.RFC.`9112`.Request.Head) -> IETF.RFC.`9110`.Status? {
            guard hasAcceptableHost(head) else { return .badRequest }
            let codings = tokens(head.headers[.transferEncoding]).filter { !$0.isEmpty }
            return codings.isEmpty || codings == ["chunked"] ? nil : .notImplemented
        }

        static func refusal<Reader: Stream.Reader & ~Copyable>(of failure: Messages<Reader>.Failure) -> IETF.RFC.`9110`.Status? where Reader.End == Void {
            switch failure {
            case .below: nil
            case .message(.message(.headSectionTooLong(IETF.RFC.`9112`.Message.Limits.default.startLine))): .uriTooLong
            case .limit, .message: .badRequest
            case .overrun: .internalServerError
            }
        }

        func refuse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ status: IETF.RFC.`9110`.Status,
            _ messages: consuming Messages<Reader>,
            _ writer: consuming Writer
        ) async where Reader.End == Void, Writer.End == Void {
            var writer = writer
            let bytes = Self.bytes(of: Self.empty(status), answering: .get, closing: true, keeping: false)
            var isWhole = false
            if let bytes { isWhole = await isWritten(bytes, to: &writer) }
            await end(writer, isWhole: isWhole)
            await linger(messages.surrender())
        }
    }
#endif
