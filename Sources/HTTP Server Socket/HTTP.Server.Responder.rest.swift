#if Socket && !os(Windows)
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        static let rest = 64 * 1024

        static let linger: Duration = .seconds(1)

        static func discard(_ messages: inout Messages, upTo bound: Int) async -> IETF.RFC.`9110`.Message.Trailers? {
            var room = bound
            while true {
                let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
                do throws(Messages.Failure) {
                    event = try await messages.next()
                } catch {
                    return nil
                }
                switch event {
                case .body(let bytes):
                    guard bytes.count <= room else { return nil }
                    room -= bytes.count

                case .end(let trailers):
                    return trailers

                case .head, nil:
                    return nil
                }
            }
        }

        static func linger(_ messages: consuming Messages) async {
            do {
                _ = try await ContinuousClock().within(linger) { () async throws(Never) in
                    await discard(&messages, upTo: .max)
                }
            } catch {}
            await messages.surrender().close()
        }
    }
#endif
