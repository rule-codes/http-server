#if Socket && !os(Windows)
    import Clock_Concurrency
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        typealias Messages = Stream.Messages<Socket.Reader, IETF.RFC.`9112`.Connection.Server.Decoder>

        static let held = Cardinal(UInt(128 * 1024))

        func converse(_ connection: consuming Socket.Connection, _ id: Int, _ exchanges: Exchanges) async {
            var messages = Messages(connection.reader, IETF.RFC.`9112`.Connection.Server.Decoder(), limit: Self.held)
            var writer = connection.writer
            conversation: while exchanges.idle(id) {
                let head: IETF.RFC.`9112`.Request.Head
                do throws(Messages.Failure) {
                    guard case .head(let next) = try await messages.next() else { break conversation }
                    head = next
                } catch {
                    break conversation
                }
                guard exchanges.busy(id) else { break conversation }
                let clock = ContinuousClock()
                let started = clock.now
                let method = head.line.method
                let target = head.line.target.semantic
                let path = Swift.String((target.reference ?? "/").prefix { $0 != "?" && $0 != "#" })
                let type = head.headers[.contentType].first.flatMap { IETF.RFC.`9110`.MediaType(parsing: $0.text) }
                let limit = limit(type)
                var content: [Byte] = []
                var over = false
                body: while true {
                    let event: IETF.RFC.`9112`.Connection.Server.Decoder.Event?
                    do throws(Messages.Failure) {
                        event = try await messages.next()
                    } catch {
                        break conversation
                    }
                    switch event {
                    case .body(let bytes):
                        guard !over else { continue }
                        if content.count + bytes.count > limit {
                            over = true
                            content = []
                        } else {
                            content.append(contentsOf: bytes)
                        }

                    case .end:
                        break body

                    case .head, nil:
                        break conversation
                    }
                }
                let tokens = head.headers[.connection].flatMap {
                    $0.text.lowercased().split(separator: ",").map { Swift.String($0.drop { $0 == " " || $0 == "\t" }.reversed().drop { $0 == " " || $0 == "\t" }.reversed()) }
                }
                let older = head.line.version < IETF.RFC.`9112`.Version.value
                let keeping = older && tokens.contains("keep-alive") && !tokens.contains("close")
                let closing = older ? !keeping : !messages.decoder.connection.isReusable
                let request = IETF.RFC.`9110`.Message.Request(
                    method: method,
                    target: target,
                    headers: head.headers,
                    content: content.isEmpty ? nil : content
                )
                var answered: HTTP.Server.Answer?
                if over {
                    answered = .whole(IETF.RFC.`9110`.Message.Response(status: .contentTooLarge))
                } else {
                    do {
                        answered = try await ContinuousClock().within(deadline) { () async throws(CancellationError) -> HTTP.Server.Answer? in
                            let answered = await answer(request)
                            if Task.isCancelled { throw CancellationError() }
                            return answered
                        }
                    } catch {
                        answered = nil
                    }
                }
                let ending = closing || exchanges.stopping
                switch answered {
                case nil:
                    log(.cut(method: method.description, path: path, after: deadline))
                    let refused = IETF.RFC.`9110`.Message.Response<[Byte]>(
                        status: .serviceUnavailable,
                        headers: [HTTP.Server.Responder.unstored]
                    )
                    guard await Self.write(refused, answering: method, closing: ending, keeping: keeping && !ending, to: &writer) else { break conversation }

                case .whole(let whole):
                    guard await Self.write(whole, answering: method, closing: ending, keeping: keeping && !ending, to: &writer) else { break conversation }
                    log(.answered(method: method.description, path: path, status: whole.status.code, after: clock.now - started))

                case .streamed(let streamed):
                    log(.answered(method: method.description, path: path, status: streamed.status.code, after: clock.now - started))
                    exchanges.streaming(id)
                    await stream(streamed, answering: method, reading: messages, writing: writer)
                    return
                }
                if ending { break conversation }
            }
            await writer.close()
            await messages.surrender().close()
        }
    }

    extension HTTP.Server.Responder {
        static let unstored = IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store"))

        static let close = IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "close"))

        static let keepAlive = IETF.RFC.`9110`.Field(name: .connection, value: IETF.RFC.`9110`.Field.Value(unchecked: "keep-alive"))

        static func write(
            _ answer: IETF.RFC.`9110`.Message.Response<[Byte]>,
            answering method: IETF.RFC.`9110`.Method,
            closing: Bool,
            keeping: Bool = false,
            to writer: inout Socket.Writer
        ) async -> Bool {
            var response = IETF.RFC.`9112`.Message.Response(answer)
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
                response.headers.append(close)
            } else if keeping {
                response.headers.append(keepAlive)
            }
            var bytes: [Byte] = []
            do throws(IETF.RFC.`9112`.Response.Head.Error) {
                try response.serialize(answering: method, into: &bytes)
            } catch {
                return false
            }
            do throws(Socket.Failure) {
                try await writer.write(bytes.span)
            } catch {
                return false
            }
            return true
        }
    }
#endif
