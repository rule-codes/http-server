#if Socket && !os(Windows)
    import Byte
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import Stream

    extension HTTP.Server.Responder {
        static let piece = 64 * 1024

        func write<Writer: Stream.Writer & ~Copyable & Sendable>(_ bytes: [Byte], to writer: inout Writer) async throws(Clock.Interruption<Writer.Failure>) {
            var start = 0
            while start < bytes.count {
                let end = min(start + Self.piece, bytes.count)
                try await clock.within(limits.write) { () async throws(Writer.Failure) in
                    try await writer.write(bytes.span.extracting(start..<end))
                }
                start = end
            }
        }

        func isWritten<Writer: Stream.Writer & ~Copyable & Sendable>(_ bytes: [Byte], to writer: inout Writer) async -> Bool {
            do throws(Clock.Interruption<Writer.Failure>) {
                try await write(bytes, to: &writer)
            } catch {
                return false
            }
            return true
        }

        func end<Writer: Stream.Writer & ~Copyable & Sendable>(_ writer: consuming Writer, isWhole: Bool) async where Writer.End == Void {
            guard isWhole else { return await writer.close() }
            var held: Writer? = consume writer
            do throws(Clock.Interruption<Writer.Failure>) {
                try await clock.within(limits.write) { () async throws(Writer.Failure) in try await held.take()?.finish() }
            } catch {}
        }
    }
#endif
