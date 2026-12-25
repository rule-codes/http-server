#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112

    extension HTTP.Server.Responder {
        struct Delivery: Sendable {
            let coded: Bool

            let content: Bool

            init(of status: IETF.RFC.`9110`.Status, answering method: IETF.RFC.`9110`.Method, version: IETF.RFC.`9110`.Version) {
                self.coded = Self.isCoded(status, answering: method, version: version)
                self.content =
                    method != .head && !status.isInformational && status.code != 204 && status.code != 304
                    && !(method == .connect && status.isSuccessful)
            }
        }
    }

    extension HTTP.Server.Responder.Delivery {
        static func isCoded(_ status: IETF.RFC.`9110`.Status, answering method: IETF.RFC.`9110`.Method, version: IETF.RFC.`9110`.Version) -> Bool {
            version >= IETF.RFC.`9112`.Version.value && !status.isInformational && status.code != 204
                && !(method == .connect && status.isSuccessful)
        }
    }
#endif
