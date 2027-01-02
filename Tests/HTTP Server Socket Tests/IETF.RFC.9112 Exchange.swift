#if Socket && !os(Windows)
    struct Exchange {
        enum End {
            case server
            case client
            case silence
        }

        struct Answer: Equatable {
            var status: Int
            var content: Swift.String
        }

        var sent: Swift.String
        var answers: [Answer]
        var end: End = .server
        var isRead = true
    }

    extension Exchange {
        static func refused(_ sent: Swift.String, _ status: Int = 400) -> Self {
            Self(sent: sent, answers: [Answer(status: status, content: "")])
        }

        static func reached(_ sent: Swift.String, _ content: Swift.String = "localhost||", status: Int = 200) -> Self {
            Self(sent: sent, answers: [Answer(status: status, content: content)])
        }
    }
#endif
