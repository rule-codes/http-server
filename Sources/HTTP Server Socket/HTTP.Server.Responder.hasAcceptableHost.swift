#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112

    extension HTTP.Server.Responder {
        static func hasAcceptableHost(_ head: IETF.RFC.`9112`.Request.Head) -> Bool {
            let values = head.headers[.host]
            guard let value = values.first else { return head.line.version < IETF.RFC.`9112`.Version.value }
            return values.count == 1 && isHost(value.text)
        }

        private static func isHost(_ text: String) -> Bool {
            if text.isEmpty { return true }
            do throws(IETF.RFC.`9110`.Host.Error) {
                _ = try IETF.RFC.`9110`.Host(text)
                return true
            } catch {
                return false
            }
        }
    }
#endif
