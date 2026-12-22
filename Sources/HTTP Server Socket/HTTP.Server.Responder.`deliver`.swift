#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import Ownership
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110
    import IETF_RFC_9112
    import Socket
    import Stream

    extension HTTP.Server.Responder {
        func stream(
            _ answer: IETF.RFC.`9110`.Message.Response<HTTP.Server.Answer.Chunks>,
            answering method: IETF.RFC.`9110`.Method,
            reading messages: consuming Messages,
            writing writer: consuming Socket.Writer
        ) async {
            var headers = answer.headers
            if headers[.cacheControl].isEmpty { headers.append(Self.unstored) }
            headers.remove(Self.buffering.name)
            headers.append(Self.buffering)
            headers.remove(.contentLength)
            headers.remove(.transferEncoding)
            headers.append(Self.chunked)
            headers.append(Self.close)
            let head = IETF.RFC.`9112`.Response.Head(
                line: IETF.RFC.`9112`.Response.Line(version: IETF.RFC.`9112`.Version.value, status: answer.status, reason: answer.reason),
                headers: headers,
                length: .chunked
            )
            var bytes: [Byte] = []
            do throws(IETF.RFC.`9112`.Response.Head.Error) {
                try IETF.RFC.`9112`.Response.Head.Coder<ArraySlice<Byte>, [Byte]>().serialize(head, into: &bytes)
            } catch {
                await writer.close()
                await messages.surrender().close()
                return
            }
            guard method != .head else {
                do throws(Socket.Failure) {
                    try await writer.write(bytes.span)
                } catch {}
                await writer.close()
                await messages.surrender().close()
                return
            }
            let (relay, feed) = AsyncStream<[Byte]>.makeStream()
            let chunks = answer.content
            let pump = Task {
                if let chunks {
                    for await chunk in chunks { feed.yield(chunk) }
                }
                feed.finish()
            }
            let rest = Ownership.Latch(messages.surrender())
            let watcher = Task {
                guard let rest = rest.take() else { return }
                await Self.watch(rest, pump)
            }
            await Self.deliver(bytes, relay, pump, writing: &writer)
            await writer.close()
            watcher.cancel()
            await watcher.value
        }

        static func deliver(
            _ head: [Byte],
            _ relay: AsyncStream<[Byte]>,
            _ pump: Task<Void, Never>,
            writing writer: inout Socket.Writer
        ) async {
            defer { pump.cancel() }
            do throws(Socket.Failure) {
                try await writer.write(head.span)
                for await chunk in relay where !chunk.isEmpty {
                    try await writer.write(framed(chunk).span)
                }
                pump.cancel()
                try await writer.write(last.span)
            } catch {}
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
