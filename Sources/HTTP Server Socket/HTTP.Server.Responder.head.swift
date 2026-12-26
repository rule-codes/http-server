#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Stream

    extension HTTP.Server.Responder {
        func isRead<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(_ arrival: Arrival<Reader, Writer>) async -> Bool {
            do {
                return try await bounded { () async throws(CancellationError) -> Bool in
                    do throws(HTTP.Server.Body.Error) {
                        while try await arrival.next() != nil {}
                    } catch {
                        return false
                    }
                    return true
                }
            } catch {
                return false
            }
        }

        static func head(of change: Switch) -> [Byte]? {
            var headers = change.headers
            headers.remove(.connection)
            headers.remove(.upgrade)
            headers.remove(.contentLength)
            headers.remove(.transferEncoding)
            for field in change.kind.fields { headers.append(field) }
            let status = change.kind.status
            let response = IETF.RFC.`9110`.Message.Response<[Byte]>(status: status, headers: headers)
            return bytes(
                of: IETF.RFC.`9112`.Response.Head(
                    line: IETF.RFC.`9112`.Response.Line(version: IETF.RFC.`9112`.Version.value, status: response.status, reason: response.reason),
                    headers: headers
                )
            )
        }

        func hand<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ change: Switch,
            _ run: Below<Reader, Writer>.Run,
            after head: [Byte],
            during arrival: Arrival<Reader, Writer>,
            _ id: Int,
            _ exchanges: Exchanges,
            method: IETF.RFC.`9110`.Method,
            target: IETF.RFC.`9110`.Target,
            since started: ContinuousClock.Instant
        ) async {
            let method = method.description
            let path = Self.logged(target)
            guard var writer = arrival.writer() else { return }
            guard let messages = arrival.messages() else {
                await writer.close()
                return
            }
            let clock = ContinuousClock()
            do throws(Writer.Failure) {
                try await writer.write(head.span)
            } catch {
                await writer.close()
                await messages.surrender().close()
                return
            }
            log(.answered(method: method, path: path, status: change.kind.status.code, after: clock.now - started))
            let stop = exchanges.switched(id)
            let connection = Stream.Duplex(reader: messages.surrender(), writer: writer)
            if !(await run(connection, stop)) {
                log(.cut(method: method, path: path, after: clock.now - started))
            }
        }

        static func tokens(_ fields: some Swift.Sequence<IETF.RFC.`9110`.Field.Value>) -> [Swift.String] {
            fields.flatMap {
                $0.text.lowercased().split(separator: ",").map {
                    Swift.String($0.drop { $0 == " " || $0 == "\t" }.reversed().drop { $0 == " " || $0 == "\t" }.reversed())
                }
            }
        }
    }

    extension HTTP.Server.Responder {
        func stream<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ chunks: HTTP.Server.Answer.Chunks?,
            after framing: Framing,
            _ delivery: Delivery,
            during arrival: Arrival<Reader, Writer>,
            keeping: Bool,
            _ exchange: Streaming
        ) async -> Line<Reader, Writer>? {
            guard var writer = arrival.writer() else { return nil }
            guard delivery.content else {
                let written = await isWritten(framing.head, to: &writer)
                return await resume(written && keeping, writer, arrival, isWhole: written)
            }
            let (relay, feed) = AsyncStream<Part>.makeStream()
            let (written, room) = AsyncStream<Void>.makeStream()
            let pump = Task {
                if let chunks {
                    var written = written.makeAsyncIterator()
                    do throws(HTTP.Server.Answer.Chunks.Error) {
                        for try await chunk in chunks {
                            feed.yield(.chunk(chunk))
                            _ = await written.next()
                        }
                        if !Task.isCancelled { feed.yield(.end) }
                    } catch {
                        feed.yield(.failed)
                    }
                } else {
                    feed.yield(.end)
                }
                feed.finish()
            }
            let watcher = Task {
                for await _ in arrival.end() {}
                guard !Task.isCancelled, let messages = arrival.messages() else { return }
                await Self.watch(messages, arrival, pump, keeping: keeping)
            }
            let outcome = await deliver(framing, relay, room, pump, writing: &writer, arrival: arrival, chunks: chunks)
            if outcome == .cut { log(.cut(method: exchange.method.description, path: Self.logged(exchange.target), after: ContinuousClock().now - exchange.started)) }
            if outcome == .expired { log(.cut(method: exchange.method.description, path: Self.logged(exchange.target), after: limits.write)) }
            if outcome == .whole, keeping {
                watcher.cancel()
                await watcher.value
                return await resume(!arrival.isAbandoned, writer, arrival, isWhole: true)
            }
            await end(writer, isWhole: outcome == .whole && !Task.isCancelled)
            if let rest = arrival.unfinished() { await linger(rest.surrender()) }
            watcher.cancel()
            await watcher.value
            await arrival.messages()?.surrender().close()
            return nil
        }

        private func resume<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ keeping: Bool,
            _ writer: consuming Writer,
            _ arrival: Arrival<Reader, Writer>,
            isWhole: Bool
        ) async -> Line<Reader, Writer>? {
            let ended = arrival.trailers != nil
            guard var messages = arrival.messages() else {
                await end(writer, isWhole: isWhole)
                return nil
            }
            if keeping, !arrival.isBroken {
                if ended { return Line(messages: messages, writer: writer) }
                if await arrival.discard(&messages, upTo: Self.rest) != nil {
                    return Line(messages: messages, writer: writer)
                }
            }
            await end(writer, isWhole: isWhole)
            if ended {
                await messages.surrender().close()
            } else {
                await linger(messages.surrender())
            }
            return nil
        }

        private func deliver<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ framing: Framing,
            _ relay: AsyncStream<Part>,
            _ room: AsyncStream<Void>.Continuation,
            _ pump: Task<Void, Never>,
            writing writer: inout Writer,
            arrival: Arrival<Reader, Writer>,
            chunks: HTTP.Server.Answer.Chunks?
        ) async -> Outcome {
            defer { pump.cancel() }
            var remaining = framing.stated
            do throws(Clock.Interruption<Writer.Failure>) {
                if remaining == 0 { arrival.answer() }
                try await write(framing.head, to: &writer)
                for await part in relay {
                    switch part {
                    case .chunk(let chunk):
                        if !chunk.isEmpty {
                            if let left = remaining {
                                guard chunk.count <= left else { return .cut }
                                remaining = left - chunk.count
                                if remaining == 0 { arrival.answer() }
                            }
                            try await write(framing.coded ? Self.framed(chunk) : chunk, to: &writer)
                        }
                        room.yield()

                    case .end:
                        guard remaining ?? 0 == 0 else { return .cut }
                        if framing.coded {
                            let computed = chunks?.trailers ?? []
                            guard let last = Self.last(IETF.RFC.`9110`.Message.Trailers(Array(framing.trailers) + Array(computed))) else { return .cut }
                            arrival.answer()
                            try await write(last, to: &writer)
                        }
                        return .whole

                    case .failed:
                        return .cut
                    }
                }
            } catch {
                if case .expired = error { return .expired }
                return .gone
            }
            return .gone
        }

        static func head(
            of answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>,
            _ delivery: Delivery,
            closing: Bool,
            keeping: Bool
        ) -> Framing? {
            guard let opening = Opening(answer) else { return nil }
            var headers = opening.headers
            let stated = opening.stated
            headers.remove(.transferEncoding)
            let coded = delivery.coded && stated == nil
            if coded { headers.append(chunked) }
            let trailers = answer.trailers
            if coded, !trailers.isEmpty, last(trailers) == nil { return nil }
            let ending = closing || !(coded || stated != nil || !delivery.content) || tokens(headers[.connection]).contains("close")
            if ending {
                headers.remove(.connection)
                headers.append(close)
            } else if keeping {
                headers.remove(.connection)
                headers.append(keepAlive)
            }
            let length: IETF.RFC.`9112`.Message.Body.Length =
                if coded { .chunked } else if let stated { .length(Cardinal(UInt(stated))) } else { .untilClose }
            let head = IETF.RFC.`9112`.Response.Head(
                line: IETF.RFC.`9112`.Response.Line(version: IETF.RFC.`9112`.Version.value, status: answer.status, reason: answer.reason),
                headers: headers,
                length: length
            )
            guard let bytes = bytes(of: head) else { return nil }
            return Framing(head: bytes, coded: coded, stated: delivery.content ? stated : nil, ending: ending, trailers: trailers)
        }

        static func watch<Reader: Stream.Reader & ~Copyable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ messages: consuming Messages<Reader>,
            _ arrival: Arrival<Reader, Writer>,
            _ pump: Task<Void, Never>,
            keeping: Bool
        ) async where Reader.End == Void {
            var messages = messages
            if keeping {
                do throws(Messages<Reader>.Failure) {
                    switch try await messages.next() {
                    case .begun where arrival.isAnswered:
                        arrival.restore(messages)
                        return

                    case nil:
                        pump.cancel()
                        arrival.abandon()
                        await messages.surrender().close()
                        return

                    default:
                        arrival.abandon()
                    }
                } catch {
                    if Task.isCancelled {
                        arrival.restore(messages)
                        return
                    }
                    pump.cancel()
                    arrival.abandon()
                    await messages.surrender().close()
                    return
                }
            }
            var discarded = Stream.Messages(messages.surrender(), Discard(), limit: Cardinal(UInt(4096)))
            while true {
                do throws(Stream.Messages<Stream.Prefixed<Reader>, Discard>.Failure) {
                    guard try await discarded.next() != nil else { break }
                } catch {
                    break
                }
            }
            pump.cancel()
            await discarded.surrender().close()
        }

        static func last(_ trailers: IETF.RFC.`9110`.Message.Trailers) -> [Byte]? {
            var bytes: [Byte] = []
            do throws(IETF.RFC.`9112`.Transfer.Coding.Chunked.Error) {
                try IETF.RFC.`9112`.Transfer.Coding.Chunked.Coder<ArraySlice<Byte>, [Byte]>().serialize(last: trailers, into: &bytes)
            } catch {
                return nil
            }
            return bytes
        }

        static func framed(_ chunk: [Byte]) -> [Byte] {
            var bytes = [Byte](utf8: Swift.String(chunk.count, radix: 16))
            bytes.append(contentsOf: crlf)
            bytes.append(contentsOf: chunk)
            bytes.append(contentsOf: crlf)
            return bytes
        }

        static let proceed = [Byte](utf8: "HTTP/1.1 100 Continue\r\n\r\n")

        static let crlf = [Byte](utf8: "\r\n")

        static let buffering = IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Accel-Buffering"), value: IETF.RFC.`9110`.Field.Value(unchecked: "no"))

        static let chunked = IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "chunked"))
    }
#endif
