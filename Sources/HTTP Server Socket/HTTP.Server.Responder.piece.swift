#if Socket && !os(Windows)
    import Byte
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import Socket

    extension HTTP.Server.Responder {
        static let piece = 64 * 1024

        func write(_ bytes: [Byte], to writer: inout Socket.Writer) async throws(Clock.Interruption<Socket.Failure>) {
            var start = 0
            while start < bytes.count {
                let end = min(start + Self.piece, bytes.count)
                try await clock.within(limits.write) { () async throws(Socket.Failure) in
                    try await writer.write(bytes.span.extracting(start..<end))
                }
                start = end
            }
        }
    }
#endif
