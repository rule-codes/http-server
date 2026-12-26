#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112

    extension HTTP.Server.Responder {
        static func hasAcceptableHost(_ head: IETF.RFC.`9112`.Request.Head) -> Bool {
            if head.headers[.host].isEmpty { return head.line.version < IETF.RFC.`9112`.Version.value }
            return hasAcceptableHost(head.headers)
        }

        static func hasAcceptableHost(_ headers: IETF.RFC.`9110`.Message.Headers) -> Bool {
            let values = headers[.host]
            return values.count == 1 && values.allSatisfy { isHost($0.text) }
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
