#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    extension HTTP.Server.Responder {
        struct Opening: Sendable {
            var headers: IETF.RFC.`9110`.Message.Headers
            let stated: Int?
        }
    }

    extension HTTP.Server.Responder.Opening {
        init?(_ headers: IETF.RFC.`9110`.Message.Headers, _ status: IETF.RFC.`9110`.Status) {
            var headers = headers
            let lengths = headers[.contentLength].map(\.text)
            var stated: Int?
            if !lengths.isEmpty {
                guard lengths.count == 1, !lengths[0].isEmpty, lengths[0].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let count = Int(lengths[0]) else { return nil }
                stated = count
            }
            if status.isInformational || status.code == 204 {
                headers.remove(.contentLength)
                stated = nil
            }
            self.init(headers: headers, stated: stated)
        }

        init?(_ answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>) {
            var headers = answer.headers
            let fields = answer.content?.fields ?? .all
            if fields.contains(.unstored), headers[.cacheControl].isEmpty { headers.append(HTTP.Server.Responder.unstored) }
            if fields.contains(.unbuffered) {
                headers.remove(HTTP.Server.Responder.buffering.name)
                headers.append(HTTP.Server.Responder.buffering)
            }
            self.init(headers, answer.status)
        }
    }
#endif
