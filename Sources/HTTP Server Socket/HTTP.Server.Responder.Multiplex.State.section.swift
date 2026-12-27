#if Socket && !os(Windows)
    import Addition
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_7541
    import IETF_RFC_9110
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex.State {
        mutating func receive(
            _ input: borrowing Span<Byte>,
            for multiplex: HTTP.Server.Responder.Multiplex
        ) -> Int {
            var taken = 0
            do throws(IETF.RFC.`9113`.Frame.Error) {
                while stage == .running,
                    let step = try engine.receive(input.extracting(taken...), at: elapsed())
                {
                    taken = max(0, min(Addition.saturating(taken, step.count), input.count))
                    if let event = step.event { receive(event, for: multiplex) }
                }
            } catch {
                refusals += 1
                finish()
            }
            if !engine.output.isEmpty { wake() }
            return stage == .running ? taken : input.count
        }

        private mutating func receive(
            _ event: IETF.RFC.`9113`.Connection.Event,
            for multiplex: HTTP.Server.Responder.Multiplex
        ) {
            switch event {
            case .headers(let headers):
                if exchanges[headers.stream] == nil {
                    open(headers, for: multiplex)
                } else {
                    close(headers)
                }

            case .data(let data):
                receive(data)

            case .reset(let reset):
                abandon(reset.stream)

            case .refused(let error):
                refusals += 1
                if case .stream(let id) = error.scope { abandon(id) }

            case .window, .settings:
                if !turns.isEmpty { wake() }

            case .promise, .acknowledged, .pong, .goaway, .priority, .unknown:
                break
            }
        }

        private mutating func open(
            _ headers: IETF.RFC.`9113`.Connection.Headers,
            for multiplex: HTTP.Server.Responder.Multiplex
        ) {
            let id = headers.stream
            guard tasks.count < most else { return fault(id, .refusedStream) }
            let request: IETF.RFC.`9113`.Request
            do throws(IETF.RFC.`9113`.Error) {
                request = try IETF.RFC.`9113`.Request(Self.section(headers))
            } catch {
                return fault(id, .protocol)
            }
            let exchange = HTTP.Server.Responder.Multiplex.Exchange(request, headers.end)
            guard !exchange.isWrong else { return fault(id, .protocol) }
            exchanges[id] = exchange
            end = nil
            tasks[id] = Task {
                await multiplex.responder.respond(
                    to: request,
                    hasContent: headers.end == .open,
                    on: id,
                    of: multiplex
                )
                multiplex.finished(id)
            }
        }

        private mutating func close(_ headers: IETF.RFC.`9113`.Connection.Headers) {
            let id = headers.stream
            guard headers.end == .ended else { return fault(id, .protocol) }
            do throws(IETF.RFC.`9113`.Error) {
                let trailers = try IETF.RFC.`9110`.Message.Trailers(Self.section(headers))
                if exchanges[id]?.isArriving ?? false { exchanges[id]?.progress = .ended(trailers) }
            } catch {
                return fault(id, .protocol)
            }
            guard !(exchanges[id]?.isWrong ?? false) else { return fault(id, .protocol) }
            exchanges[id]?.reader.take()?.finish()
        }

        private mutating func receive(_ data: IETF.RFC.`9113`.Frame.Data) {
            let id = data.stream
            guard let exchange = exchanges[id] else { return credit(data.size) }
            exchanges[id]?.count = Addition.saturating(exchange.count, data.bytes.count)
            if data.end == .ended, exchange.isArriving { exchanges[id]?.progress = .ended([]) }
            guard !(exchanges[id]?.isWrong ?? false) else {
                credit(data.size)
                return fault(id, .protocol)
            }
            exchanges[id]?.arrived.append(contentsOf: data.bytes)
            exchanges[id]?.reader.take()?.finish()
            credit(data.size - data.bytes.count, on: id)
        }

        private static func section(
            _ headers: IETF.RFC.`9113`.Connection.Headers
        )
            -> IETF.RFC.`9113`.Field.Section
        {
            IETF.RFC.`9113`.Field.Section(headers.fields.map { IETF.RFC.`9113`.Field($0) })
        }
    }
#endif
