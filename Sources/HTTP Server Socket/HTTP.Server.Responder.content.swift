#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_3986
    import IETF_RFC_9110
    import IETF_RFC_9113

    extension HTTP.Server.Responder {
        func respond(
            to asked: IETF.RFC.`9113`.Request,
            hasContent: Bool,
            on id: IETF.RFC.`9113`.Stream.ID,
            of multiplex: Multiplex
        ) async {
            let started = ContinuousClock().now
            let type = asked.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
            let limit = limit(type)
            let request = Self.request(asked, hasContent && asked.control.method != .connect ? multiplex.body(of: id, upTo: limit) : nil)
            let exchange = Streaming(method: request.method, target: request.target, started: started)
            let reply: Reply? =
                if Self.hasAcceptableHost(request.headers) {
                    await answer(request, multiplex.facts) { await Self.content(on: id, of: multiplex, upTo: limit) }
                } else {
                    .answer(.whole(Self.empty(.badRequest)))
                }
            guard multiplex.isOpen(id) else { return }
            var answered: HTTP.Server.Answer?
            switch reply {
            case .answer(let answer):
                answered = answer

            case .switching:
                refused(exchange)
                return multiplex.reset(id, .http11Required)

            case nil:
                break
            }
            if let status = multiplex.refusal(of: id) { answered = .whole(IETF.RFC.`9110`.Message.Response(status: status)) }
            switch answered {
            case .streamed(let streamed):
                await stream(streamed, on: id, of: multiplex, exchange)

            case .whole(let whole):
                await write(whole, on: id, of: multiplex, exchange)

            case nil:
                let outcome = await multiplex.deliver(Self.unavailable, answering: exchange.method, on: id)
                let isSent = outcome == .whole || outcome == .expired
                cut(exchange, sending: isSent ? Self.unavailable.status : nil, after: ContinuousClock().now - started)
            }
        }

        private func write(
            _ answer: IETF.RFC.`9110`.Message.Response<[Byte]>,
            on id: IETF.RFC.`9113`.Stream.ID,
            of multiplex: Multiplex,
            _ exchange: Streaming
        ) async {
            var status = answer.status
            var outcome = await multiplex.deliver(answer, answering: exchange.method, on: id)
            if outcome == nil {
                refused(exchange)
                status = Self.failure.status
                outcome = await multiplex.deliver(Self.failure, answering: exchange.method, on: id)
            }
            switch outcome {
            case .whole: answeredWith(status, exchange)
            case .expired: cut(exchange, sending: status, after: limits.write)
            case .cut, .gone, nil: break
            }
        }

        private func stream(
            _ answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>,
            on id: IETF.RFC.`9113`.Stream.ID,
            of multiplex: Multiplex,
            _ exchange: Streaming
        ) async {
            let delivery = Delivery(of: answer.status, answering: exchange.method, version: multiplex.facts.version)
            guard
                let opening = Opening(answer),
                let head = Multiplex.Parcel.head(answer.status, opening.headers, delivery),
                Multiplex.Parcel.trailers(answer.trailers) != nil
            else {
                refused(exchange)
                return await write(Self.failure, on: id, of: multiplex, exchange)
            }
            answeredWith(answer.status, exchange)
            var outcome = await multiplex.send([.fields(head, delivery.content ? .open : .ended)], on: id)
            if outcome == .whole, delivery.content {
                outcome = await stream(answer, stated: opening.stated, on: id, of: multiplex)
            }
            switch outcome {
            case .cut:
                cut(exchange, sending: answer.status, after: ContinuousClock().now - exchange.started)
                multiplex.reset(id, .internal)

            case .expired: cut(exchange, sending: answer.status, after: limits.write)
            case .whole, .gone: break
            }
        }

        private func stream(
            _ answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>,
            stated: Int?,
            on id: IETF.RFC.`9113`.Stream.ID,
            of multiplex: Multiplex
        ) async -> Outcome {
            var left = stated
            if let chunks = answer.content {
                do throws(HTTP.Server.Answer.Chunks.Error) {
                    for try await chunk in chunks where !chunk.isEmpty {
                        if let room = left {
                            guard chunk.count <= room else { return .cut }
                            left = room - chunk.count
                        }
                        var rest = chunk[...]
                        while !rest.isEmpty {
                            let part = rest.prefix(Self.piece)
                            rest = rest.dropFirst(Self.piece)
                            let outcome = await multiplex.send([.content(part, .open)], on: id)
                            guard outcome == .whole else { return outcome }
                        }
                    }
                } catch {
                    return multiplex.isOpen(id) ? .cut : .gone
                }
            }
            guard multiplex.isOpen(id) else { return .gone }
            let trailers = IETF.RFC.`9110`.Message.Trailers(Array(answer.trailers) + Array(answer.content?.trailers ?? []))
            guard left ?? 0 == 0, let last = Multiplex.Parcel.trailers(trailers) else { return .cut }
            return await multiplex.send([last.isEmpty ? .content([], .ended) : .fields(last, .ended)], on: id)
        }

        private static func content(on id: IETF.RFC.`9113`.Stream.ID, of multiplex: Multiplex, upTo limit: Int) async -> [Byte]? {
            var content: [Byte] = []
            do throws(HTTP.Server.Body.Error) {
                while let piece = try await multiplex.next(on: id, upTo: limit) { content.append(contentsOf: piece) }
            } catch {
                return nil
            }
            return content
        }

        private static func request(
            _ asked: IETF.RFC.`9113`.Request,
            _ body: HTTP.Server.Body?
        ) -> IETF.RFC.`9110`.Message.Request<HTTP.Server.Body> {
            var request = IETF.RFC.`9110`.Message.Request<HTTP.Server.Body>(asked, content: body)
            if case .origin(let path, let query) = asked.control.path { request.target = .origin(path: path, query: query) }
            if let authority = asked.control.authority {
                request.headers.remove(.host)
                request.headers.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: text(of: authority))))
            }
            return request
        }

        private func answeredWith(_ status: IETF.RFC.`9110`.Status, _ exchange: Streaming) {
            log(
                .answered(
                    method: exchange.method.description,
                    path: Self.logged(exchange.target),
                    status: status.code,
                    after: ContinuousClock().now - exchange.started
                )
            )
        }

        private func refused(_ exchange: Streaming) {
            log(.unwritable(method: exchange.method.description, path: Self.logged(exchange.target)))
        }

        private func cut(_ exchange: Streaming, sending status: IETF.RFC.`9110`.Status?, after spent: Duration) {
            log(.cut(method: exchange.method.description, path: Self.logged(exchange.target), status: status?.code, after: spent))
        }
    }
#endif
