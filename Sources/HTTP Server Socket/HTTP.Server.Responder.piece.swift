#if Socket && !os(Windows)
    import Byte
    import Clock_Concurrency
    import HTTP
    import HTTP_Server
    import Stream

    extension HTTP.Server.Responder {
        static var piece: Int { 65_536 }

        func write<Writer: Stream.Writer & ~Copyable & Sendable>(_ bytes: [Byte], to writer: inout Writer) async throws(Clock.Interruption<Writer.Failure>) {
            var rest = bytes[...]
            while !rest.isEmpty {
                let part = rest.prefix(Self.piece)
                try await clock.limited(to: limits.write) { () async throws(Writer.Failure) in try await writer.write(part.span) }
                rest = rest.dropFirst(Self.piece)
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
                try await clock.limited(to: limits.write) { () async throws(Writer.Failure) in try await held.take()?.finish() }
            } catch {}
        }
    }
#endif
