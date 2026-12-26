#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_9113

    extension HTTP.Server.Responder {
        public struct Multiplexing: Sendable, Hashable {
            public var preface: Preface

            public var settings: IETF.RFC.`9113`.Settings

            public var widening: IETF.RFC.`9113`.Frame.Window.Increment?

            public var limits: IETF.RFC.`9113`.Connection.Limits

            public init(
                preface: Preface = .refused,
                settings: IETF.RFC.`9113`.Settings = IETF.RFC.`9113`.Settings(),
                widening: IETF.RFC.`9113`.Frame.Window.Increment? = IETF.RFC.`9113`.Frame.Window.Increment(
                    rawValue: 1024 * 1024
                ),
                limits: IETF.RFC.`9113`.Connection.Limits = IETF.RFC.`9113`.Connection.Limits()
            ) {
                self.preface = preface
                self.settings = settings
                self.widening = widening
                self.limits = limits
            }
        }
    }
#endif
