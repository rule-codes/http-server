#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        func stream(
            _ chunks: HTTP.Server.Answer.Chunks?,
            after head: [Byte],
            _ delivery: Delivery,
            during arrival: Arrival
        ) async -> Bool {
            guard var writer = arrival.writer() else { return true }
            guard delivery.content else {
                do throws(Clock.Interruption<Socket.Failure>) {
                    try await write(head, to: &writer)
                } catch {}
                await writer.close()
                await arrival.messages()?.surrender().close()
                return true
            }
            let (relay, feed) = AsyncStream<[Byte]>.makeStream()
            let (written, room) = AsyncStream<Void>.makeStream()
            let pump = Task {
                if let chunks {
                    var written = written.makeAsyncIterator()
                    for await chunk in chunks {
                        feed.yield(chunk)
                        guard await written.next() != nil else { break }
                    }
                }
                feed.finish()
            }
            let watcher = Task {
                for await _ in arrival.end() {}
                guard !Task.isCancelled, let messages = arrival.messages() else { return }
                await Self.watch(messages.surrender(), pump)
            }
            let taken = await Self.deliver(head, delivery, relay, room, pump, writing: &writer, by: self)
            await writer.close()
            if let rest = arrival.unfinished() { await linger(rest.surrender()) }
            watcher.cancel()
            await watcher.value
            await arrival.messages()?.surrender().close()
            return taken
        }

        static func deliver(
            _ head: [Byte],
            _ delivery: Delivery,
            _ relay: AsyncStream<[Byte]>,
            _ room: AsyncStream<Void>.Continuation,
            _ pump: Task<Void, Never>,
            writing writer: inout Socket.Writer,
            by responder: Self
        ) async -> Bool {
            defer { pump.cancel() }
            do throws(Clock.Interruption<Socket.Failure>) {
                try await responder.write(head, to: &writer)
                for await chunk in relay {
                    if !chunk.isEmpty { try await responder.write(delivery.coded ? framed(chunk) : chunk, to: &writer) }
                    room.yield()
                }
                pump.cancel()
                if delivery.coded { try await responder.write(last, to: &writer) }
            } catch {
                if case .expired = error { return false }
            }
            return true
        }

        static func head(of answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>, _ delivery: Delivery) -> [Byte]? {
            var headers = answer.headers
            if headers[.cacheControl].isEmpty { headers.append(unstored) }
            headers.remove(buffering.name)
            headers.append(buffering)
            headers.remove(.contentLength)
            headers.remove(.transferEncoding)
            if delivery.coded { headers.append(chunked) }
            headers.append(close)
            let head = IETF.RFC.`9112`.Response.Head(
                line: IETF.RFC.`9112`.Response.Line(version: IETF.RFC.`9112`.Version.value, status: answer.status, reason: answer.reason),
                headers: headers,
                length: delivery.coded ? .chunked : .untilClose
            )
            return bytes(of: head)
        }

        static func watch(_ rest: consuming Stream.Prefixed<Socket.Reader>, _ pump: Task<Void, Never>) async {
            var discarded = Stream.Messages(rest, Discard(), limit: Cardinal(UInt(4096)))
            while true {
                do throws(Stream.Messages<Stream.Prefixed<Socket.Reader>, Discard>.Failure) {
                    guard try await discarded.next() != nil else { break }
                } catch {
                    break
                }
            }
            pump.cancel()
            await discarded.surrender().close()
        }

        static func framed(_ chunk: [Byte]) -> [Byte] {
            var bytes = [Byte](utf8: Swift.String(chunk.count, radix: 16))
            bytes.append(contentsOf: crlf)
            bytes.append(contentsOf: chunk)
            bytes.append(contentsOf: crlf)
            return bytes
        }

        static let crlf = [Byte](utf8: "\r\n")

        static let last = [Byte](utf8: "0\r\n\r\n")

        static let buffering = IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: "X-Accel-Buffering"), value: IETF.RFC.`9110`.Field.Value(unchecked: "no"))

        static let chunked = IETF.RFC.`9110`.Field(name: .transferEncoding, value: IETF.RFC.`9110`.Field.Value(unchecked: "chunked"))
    }
#endif
