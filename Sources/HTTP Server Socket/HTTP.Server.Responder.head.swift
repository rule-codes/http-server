#if Socket && !os(Windows)
    import Byte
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
#endif
