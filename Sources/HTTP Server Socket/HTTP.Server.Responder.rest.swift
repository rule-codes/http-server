#if Socket && !os(Windows)
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Stream

    extension HTTP.Server.Responder {
        static let rest = 64 * 1024

        static let silence: Duration = .seconds(1)

        static func event<Reader: Stream.Reader & ~Copyable>(
            of messages: inout Messages<Reader>
        ) async throws(Messages<Reader>.Failure) -> IETF.RFC.`9112`.Connection.Server.Decoder.Event? where Reader.End == Void {
            while let next = try await messages.next() {
                if case .request(let event) = next { return event }
            }
            return nil
        }

        static func discard<Reader: Stream.Reader & ~Copyable>(
            _ messages: inout Messages<Reader>,
            upTo bound: Int,
            pause: Duration,
            clock: some Clock.`Protocol`<Duration>
        ) async -> IETF.RFC.`9110`.Message.Trailers? where Reader.End == Void {
            var room = bound
            while true {
                let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
                do throws(Clock.Interruption<Messages<Reader>.Failure>) {
                    event = try await clock.within(pause) { () async throws(Messages<Reader>.Failure) in try await Self.event(of: &messages) }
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

        func linger<Reader: Stream.Reader & ~Copyable>(_ rest: consuming Stream.Prefixed<Reader>) async where Reader.End == Void {
            await linger(rest, on: clock)
        }

        private func linger<Reader: Stream.Reader & ~Copyable, Clocked: Clock.`Protocol`>(
            _ rest: consuming Stream.Prefixed<Reader>,
            on clock: Clocked
        ) async where Reader.End == Void, Clocked.Duration == Duration {
            var discarded = Stream.Messages(rest, Discard(), limit: Cardinal(UInt(4096)))
            let end = clock.now.advanced(by: deadline ?? Self.deadline)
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

        private static func isSending<Reader: Stream.Reader & ~Copyable>(
            _ discarded: inout Stream.Messages<Stream.Prefixed<Reader>, Discard>
        ) async -> Bool where Reader.End == Void {
            do throws(Stream.Messages<Stream.Prefixed<Reader>, Discard>.Failure) {
                return try await discarded.next() != nil
            } catch {
                return false
            }
        }

        func arriving<Reader: Stream.Reader & ~Copyable, Clocked: Clock.`Protocol`>(
            _ messages: inout Messages<Reader>,
            first: Bool,
            on clock: Clocked
        ) async -> Arriving where Reader.End == Void, Clocked.Duration == Duration {
            var end = clock.now.advanced(by: first ? limits.head : limits.silence)
            var isBegun = false
            while true {
                let event: Decoder.Event?
                do throws(Clock.Interruption<Messages<Reader>.Failure>) {
                    event = try await clock.within(.at(end)) { () async throws(Messages<Reader>.Failure) in try await messages.next() }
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
