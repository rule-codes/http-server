#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import Socket
    import Stream

    struct Pieces: Stream.Decoder {
        mutating func decode(_ input: Span<Byte>) throws(Never) -> sending Stream.Decoded<[Byte]> {
            guard !input.isEmpty else { return .more(consumed: 0) }
            var piece: [Byte] = []
            piece.reserveCapacity(input.count)
            for index in input.indices { piece.append(input[index]) }
            return .message(piece, consumed: input.count)
        }

        mutating func end(_ rest: Span<Byte>) throws(Never) -> sending [Byte]? {
            nil
        }
    }

    @Sendable func echo(_ connection: consuming HTTP.Server.Responder.Switch.Connection, _ stop: HTTP.Server.Responder.Switch.Stop) async throws(Socket.Failure) {
        let (pieces, feed) = AsyncStream<[Byte]>.makeStream()
        await connection.session(
            reading: { reader in await receive(&reader, into: feed) },
            writing: { writer in
                async let _: Void = farewell(after: stop, into: feed)
                await send(pieces, to: writer)
            }
        )
    }

    @Sendable func receive(_ reader: inout Stream.Prefixed<Socket.Reader>, into feed: AsyncStream<[Byte]>.Continuation) async {
        var chunk = [Byte]()
        while true {
            let scratch = UnsafeMutableBufferPointer<Byte>.allocate(capacity: 64)
            defer { unsafe scratch.deallocate() }
            var output = unsafe OutputSpan(buffer: scratch, initializedCount: 0)
            let end: Void?
            do throws(Socket.Failure) {
                end = try await reader.read(into: &output)
            } catch {
                _ = unsafe output.finalize(for: scratch)
                break
            }
            let count = unsafe output.finalize(for: scratch)
            chunk = unsafe [Byte](UnsafeBufferPointer(rebasing: scratch[..<count]))
            if !chunk.isEmpty { feed.yield(chunk) }
            if end != nil { break }
        }
        feed.finish()
    }

    func farewell(after stop: HTTP.Server.Responder.Switch.Stop, into feed: AsyncStream<[Byte]>.Continuation) async {
        for await _ in stop {}
        guard !Task.isCancelled else { return }
        feed.yield([Byte](utf8: "goodbye"))
        feed.finish()
    }

    func send(_ pieces: AsyncStream<[Byte]>, to writer: consuming Socket.Writer) async {
        for await piece in pieces {
            do throws(Socket.Failure) {
                try await writer.write(piece.span)
            } catch {
                break
            }
        }
        await writer.close()
    }
#endif
