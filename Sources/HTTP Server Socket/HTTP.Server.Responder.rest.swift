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

        static let silence: Duration = .seconds(1)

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

        func linger(_ messages: consuming Messages) async {
            let clock = ContinuousClock()
            let end = clock.now.advanced(by: deadline)
            var isSending = true
            while isSending {
                do {
                    isSending = try await clock.within(.at(min(end, clock.now.advanced(by: Self.silence)))) { () async throws(Never) in
                        await Self.isSending(&messages)
                    }
                } catch {
                    isSending = false
                }
            }
            await messages.surrender().close()
        }

        private static func isSending(_ messages: inout Messages) async -> Bool {
            do throws(Messages.Failure) {
                return if case .body = try await messages.next() { true } else { false }
            } catch {
                return false
            }
        }
    }
#endif
