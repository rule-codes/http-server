#if Socket && !os(Windows)
    import Cardinal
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

        static func event(of messages: inout Messages) async throws(Messages.Failure) -> IETF.RFC.`9112`.Connection.Server.Decoder.Event? {
            while let next = try await messages.next() {
                if case .request(let event) = next { return event }
            }
            return nil
        }

        static func discard(
            _ messages: inout Messages,
            upTo bound: Int,
            pause: Duration,
            clock: some Clock.`Protocol`<Duration>
        ) async -> IETF.RFC.`9110`.Message.Trailers? {
            var room = bound
            while true {
                let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
                do throws(Clock.Interruption<Messages.Failure>) {
                    event = try await clock.within(pause) { () async throws(Messages.Failure) in try await Self.event(of: &messages) }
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

        func linger(_ rest: consuming Stream.Prefixed<Socket.Reader>) async {
            await linger(rest, on: clock)
        }

        private func linger<Clocked: Clock.`Protocol`>(
            _ rest: consuming Stream.Prefixed<Socket.Reader>,
            on clock: Clocked
        ) async where Clocked.Duration == Duration {
            var discarded = Stream.Messages(rest, Discard(), limit: Cardinal(UInt(4096)))
            let end = clock.now.advanced(by: deadline)
            var isSending = true
            while isSending {
                do {
                    isSending = try await clock.within(.at(min(end, clock.now.advanced(by: Self.silence)))) { () async throws(Never) in
                        await Self.isSending(&discarded)
                    }
                } catch {
                    isSending = false
                }
            }
            await discarded.surrender().close()
        }

        private static func isSending(_ discarded: inout Stream.Messages<Stream.Prefixed<Socket.Reader>, Discard>) async -> Bool {
            do throws(Stream.Messages<Stream.Prefixed<Socket.Reader>, Discard>.Failure) {
                return try await discarded.next() != nil
            } catch {
                return false
            }
        }

        func arriving<Clocked: Clock.`Protocol`>(
            _ messages: inout Messages,
            first: Bool,
            on clock: Clocked
        ) async -> Arriving where Clocked.Duration == Duration {
            var end = clock.now.advanced(by: first ? limits.head : limits.silence)
            var isBegun = false
            while true {
                let event: Decoder.Event?
                do throws(Clock.Interruption<Messages.Failure>) {
                    event = try await clock.within(.at(end)) { () async throws(Messages.Failure) in try await messages.next() }
                } catch {
                    switch error {
                    case .expired:
                        return isBegun ? .refused(.requestTimeout) : .gone

                    case .failed(let failure):
                        return Self.refusal(of: failure).map(Arriving.refused) ?? .gone
                    }
                }
                switch event {
                case .begun:
                    isBegun = true
                    if !first { end = clock.now.advanced(by: limits.head) }

                case .request(.head(let head)):
                    return .head(head)

                case .request, nil:
                    return .gone
                }
            }
        }
    }
#endif
