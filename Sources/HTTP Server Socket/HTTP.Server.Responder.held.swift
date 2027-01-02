#if Socket && !os(Windows)
    import Clock_Concurrency
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import IETF_RFC_9113
    import Stream

    extension HTTP.Server.Responder {
        typealias Messages<Reader: Stream.Reader & ~Copyable> = Stream.Messages<Reader, Decoder> where Reader.End == Void

        static let held = Cardinal(UInt(128 * 1024))

        func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ connection: consuming Stream.Duplex<Reader, Writer>,
            _ below: Below<Reader, Writer>,
            _ id: Int,
            _ exchanges: Exchanges
        ) async where Reader.End == Void, Writer.End == Void {
            var line: Line<Reader, Writer>? = Line(
                messages: Messages(connection.reader, Decoder(preface: multiplexing.preface == .accepted ? IETF.RFC.`9113`.Connection.preface : []), limit: Self.held),
                writer: connection.writer
            )
            var isFirst = true
            while exchanges.idle(id), let open = line.take() {
                line = await exchange(open, below, first: isFirst, id, exchanges)
                isFirst = false
            }
            if let left = line.take() { await left.close(by: self) }
        }

        static func logged(_ target: IETF.RFC.`9110`.Target) -> Swift.String {
            Swift.String((target.reference ?? "/").prefix { $0 != "?" && $0 != "#" })
        }

        private func exchange<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            _ line: consuming Line<Reader, Writer>,
            _ below: Below<Reader, Writer>,
            first: Bool,
            _ id: Int,
            _ exchanges: Exchanges
        ) async -> Line<Reader, Writer>? {
            let head: IETF.RFC.`9112`.Request.Head
            switch await arriving(&line.messages, first: first, on: clock) {
            case .head(let next) where exchanges.busy(id):
                head = next

            case .multiplexed:
                let connection = Stream.Duplex(reader: line.messages.surrender(), writer: line.writer)
                await multiplex(connection, below.facts(IETF.RFC.`9113`.Version.value), until: exchanges.switched(id))
                return nil

            case .refused(let status) where exchanges.busy(id):
                if status != .requestTimeout { log(.refused(status: status.code)) }
                await refuse(status, line.messages, line.writer)
                return nil

            case .head, .refused, .gone:
                await line.close(by: self)
                return nil
            }
            let clock = ContinuousClock()
            let started = clock.now
            let method = head.line.method
            let path = Self.logged(head.line.target.semantic)
            let type = head.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
            let arrival = Arrival(line, head, limit: limit(type), pause: limits.pause, rate: limits.rate, clock: self.clock)
            if !head.length.hasBody { await arrival.drain() }
            let refusal = Self.refusal(of: head)
            let reply: Reply? =
                if let refusal { .answer(.whole(Self.empty(refusal))) } else {
                    await answer(Self.request(head, head.length.hasBody ? arrival.body : nil), below.facts(head.line.version)) { await content(of: arrival) }
                }
            var answered: HTTP.Server.Answer?
            switch reply {
            case .answer(let answer):
                answered = answer

            case .switching(let change):
                if change.kind.refusal(method: method, headers: Self.headers(of: head)) != nil {
                    answered = .whole(Self.failure)
                } else if let run = below.run(change.run), let opening = Self.head(of: change) {
                    guard await isRead(arrival), let writer = arrival.writer(), let messages = arrival.messages() else { break }
                    await hand(change, run, after: opening, over: Line(messages: messages, writer: writer), id, exchanges, method: method, target: head.line.target.semantic, since: started)
                    return nil
                } else {
                    log(.unwritable(method: method.description, path: path))
                    answered = .whole(Self.failure)
                }

            case nil:
                break
            }
            if arrival.isOver { answered = .whole(IETF.RFC.`9110`.Message.Response(status: .contentTooLarge)) }
            if arrival.isBroken { answered = nil }
            if case .streamed(let streamed) = answered {
                let delivery = Delivery(of: streamed.status, answering: method, version: head.line.version)
                let connection = arrival.connection
                let (closing, keeping) = connection.map { Self.persistence(of: head, $0.server) } ?? (true, false)
                let tunnel = method == .connect && streamed.status.isSuccessful
                let ending =
                    closing || tunnel || refusal != nil || exchanges.stopping || !(arrival.trailers != nil || arrival.isRestSmall(within: Self.rest))
                    || (delivery.content && connection?.buffered == true)
                if let framing = Self.head(of: streamed, delivery, closing: ending, keeping: keeping && !ending) {
                    log(.answered(method: method.description, path: path, status: streamed.status.code, after: clock.now - started))
                    exchanges.streaming(id)
                    return await stream(
                        streamed.content,
                        after: framing,
                        delivery,
                        during: arrival,
                        keeping: !framing.ending,
                        Streaming(method: method, target: head.line.target.semantic, started: started)
                    )
                }
                log(.unwritable(method: method.description, path: path))
                answered = .whole(Self.failure)
            }
            guard var writer = arrival.writer() else { return nil }
            guard var messages = arrival.messages() else {
                await writer.close()
                return nil
            }
            if let status = arrival.refusal {
                log(.answered(method: method.description, path: path, status: status.code, after: clock.now - started))
                await refuse(status, messages, writer)
                return nil
            }
            guard !arrival.isBroken else {
                await writer.close()
                await messages.surrender().close()
                return nil
            }
            let ended = arrival.trailers != nil
            let (closing, keeping) = Self.persistence(of: head, messages.decoder.requests.connection)
            var outgoing = Self.unavailable
            if case .whole(let whole) = answered { outgoing = whole }
            if !Delivery.isCoded(outgoing.status, answering: method, version: head.line.version) {
                outgoing.headers.remove(.transferEncoding)
            }
            let uncounted = Self.tokens(outgoing.headers[.transferEncoding]).last.map { $0 != "chunked" } ?? false
            let closes = Self.tokens(outgoing.headers[.connection]).contains("close")
            let ending =
                closing || closes || refusal != nil || uncounted || exchanges.stopping || !(ended || arrival.isRestSmall(within: Self.rest))
            var bytes = Self.bytes(of: outgoing, answering: method, closing: ending, keeping: keeping && !ending)
            if bytes == nil {
                log(.unwritable(method: method.description, path: path))
                outgoing = Self.failure
                bytes = Self.bytes(of: outgoing, answering: method, closing: ending, keeping: keeping && !ending)
            }
            var written = false
            var isExpired = false
            if let bytes {
                do throws(Clock.Interruption<Writer.Failure>) {
                    try await write(bytes, to: &writer)
                    written = true
                } catch {
                    if case .expired = error { isExpired = true }
                }
            }
            if answered == nil {
                log(.cut(method: method.description, path: path, status: written || isExpired ? outgoing.status.code : nil, after: clock.now - started))
            } else if written {
                log(.answered(method: method.description, path: path, status: outgoing.status.code, after: clock.now - started))
            } else if isExpired {
                log(.cut(method: method.description, path: path, status: outgoing.status.code, after: limits.write))
            }
            if written, !ending {
                if ended { return Line(messages: messages, writer: writer) }
                if exchanges.idle(id), await arrival.discard(&messages, upTo: Self.rest) != nil { return Line(messages: messages, writer: writer) }
            }
            await end(writer, isWhole: written)
            if written, !ended {
                await linger(messages.surrender())
            } else {
                await messages.surrender().close()
            }
            return nil
        }

        func answer(
            _ request: IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>,
            _ facts: Facts,
            reading content: nonisolated(nonsending) () async -> [Byte]?
        ) async -> Reply? {
            switch form {
            case .whole(let answer):
                guard let whole = await Self.whole(request, content) else { return nil }
                return await timed { .answer(await answer(whole, facts)) }

            case .wholeSwitching(let answer):
                guard let whole = await Self.whole(request, content) else { return nil }
                return await timed { await answer(whole, facts) }

            case .arriving(let answer):
                return await timed { .answer(await answer(request, facts)) }

            case .arrivingSwitching(let answer):
                return await timed { await answer(request, facts) }
            }
        }

        private static func whole(
            _ request: IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>,
            _ content: nonisolated(nonsending) () async -> [Byte]?
        ) async -> IETF.RFC.`9110`.Message.Request<[Byte]>? {
            var bytes: [Byte]? = nil
            if request.content != nil {
                guard let read = await content() else { return nil }
                bytes = read.isEmpty ? nil : read
            }
            return IETF.RFC.`9110`.Message.Request(method: request.method, target: request.target, headers: request.headers, content: bytes)
        }

        private func content<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(of arrival: Arrival<Reader, Writer>) async -> [Byte]? {
            var content: [Byte] = []
            do throws(HTTP.Server.Body.Error) {
                while let piece = try await arrival.next() { content.append(contentsOf: piece) }
            } catch {
                if arrival.isOver, arrival.isRestSmall(within: Self.rest) { await arrival.drain() }
                return nil
            }
            return content
        }

        func bounded<Value: Sendable, Failure: Swift.Error>(
            _ work: nonisolated(nonsending) () async throws(Failure) -> Value
        ) async throws(Clock.Interruption<Failure>) -> Value {
            guard let deadline else {
                do throws(Failure) { return try await work() } catch { throw .failed(error) }
            }
            return try await clock.within(deadline, work)
        }

        private func timed(_ answer: nonisolated(nonsending) () async -> Reply) async -> Reply? {
            do {
                return try await bounded { () async throws(CancellationError) -> Reply in
                    let answered = await answer()
                    if Task.isCancelled { throw CancellationError() }
                    return answered
                }
            } catch {
                return nil
            }
        }
    }

    extension HTTP.Server.Responder {
        static func request<Content>(_ head: IETF.RFC.`9112`.Request.Head, _ content: Content?) -> IETF.RFC.`9110`.Message.Request<Content> {
            IETF.RFC.`9110`.Message.Request(
                method: head.line.method,
                target: head.line.target.semantic,
                headers: headers(of: head),
                content: content
            )
        }

        static func headers(of head: IETF.RFC.`9112`.Request.Head) -> IETF.RFC.`9110`.Message.Headers {
            var headers = head.headers
            if let host = host(of: head.line.target) {
                headers.remove(.host)
                headers.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: host)))
            }
            if head.line.version < IETF.RFC.`9112`.Version.value { headers.remove(.upgrade) }
            return headers
        }

        static func persistence(
            of head: IETF.RFC.`9112`.Request.Head,
            _ connection: IETF.RFC.`9112`.Connection.Server
        ) -> (closing: Bool, keeping: Bool) {
            guard head.line.version < IETF.RFC.`9112`.Version.value else {
                return (connection.closesAfterMessage || !connection.isReusable, false)
            }
            let tokens = tokens(head.headers[.connection])
            let keeping = tokens.contains("keep-alive") && !tokens.contains("close")
            return (!keeping, keeping)
        }
    }

    extension HTTP.Server.Responder {
        static let unstored = IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store"))

        static let close = IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "close"))

        static let keepAlive = IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "keep-alive"))

        static func empty(_ status: IETF.RFC.`9110`.Status) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
            IETF.RFC.`9110`.Message.Response(status: status, headers: [unstored])
        }

        static let failure = empty(.internalServerError)

        static let unavailable = empty(.serviceUnavailable)

        static func bytes(of head: IETF.RFC.`9112`.Response.Head) -> [Byte]? {
            var bytes: [Byte] = []
            do throws(IETF.RFC.`9112`.Response.Head.Error) {
                try IETF.RFC.`9112`.Response.Head.Coder<ArraySlice<Byte>, [Byte]>().serialize(head, into: &bytes)
            } catch {
                return nil
            }
            return bytes
        }

        static func bytes(
            of answer: IETF.RFC.`9110`.Message.Response<[Byte]>,
            answering method: IETF.RFC.`9110`.Method,
            closing: Bool,
            keeping: Bool
        ) -> [Byte]? {
            var response = answer
            let status = response.status.code
            let bodiless = response.status.isInformational || status == 204 || status == 304
            if !bodiless, response.headers[.contentLength].isEmpty, response.headers[.transferEncoding].isEmpty {
                response.headers.append(
                    IETF.RFC.`9110`.Field(
                        name: .contentLength,
                        value: IETF.RFC.`9110`.Field.Value(unchecked: "\((answer.content ?? []).count)")
                    )
                )
            }
            if closing {
                if !tokens(response.headers[.connection]).contains("close") { response.headers.append(close) }
            } else if keeping {
                response.headers.append(keepAlive)
            }
            let head: IETF.RFC.`9112`.Response.Head
            do throws(IETF.RFC.`9112`.Response.Head.Error) {
                head = try IETF.RFC.`9112`.Response.Head(response, answering: method)
            } catch {
                return nil
            }
            guard var bytes = bytes(of: head) else { return nil }
            switch head.length {
            case .none:
                break

            case .length, .untilClose, .tunnel:
                bytes.append(contentsOf: response.content ?? [])

            case .chunked:
                do throws(IETF.RFC.`9112`.Transfer.Coding.Chunked.Error) {
                    let result = IETF.RFC.`9112`.Transfer.Coding.Chunked.Result(data: response.content ?? [], extensions: [], trailers: Array(response.trailers))
                    try IETF.RFC.`9112`.Transfer.Coding.Chunked.Coder<ArraySlice<Byte>, [Byte]>().serialize(result, into: &bytes)
                } catch {
                    return nil
                }
            }
            return bytes
        }
    }
#endif
