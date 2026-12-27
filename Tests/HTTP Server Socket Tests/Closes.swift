#if Socket && !os(Windows)
    import Byte
    import Stream
    import Stream_Test_Support
    import Synchronization

    final class Closes: Sendable {
        // SAFETY: a Mutex, not an actor: a reader or a writer counts its close in one step, none across an await.
        private let counts = Mutex((readers: 0, writers: 0))

        var readers: Int { counts.withLock { $0.readers } }

        var writers: Int { counts.withLock { $0.writers } }

        func counting(_ connection: consuming Stream.Memory.Duplex) -> Stream.Duplex<Reader, Writer> {
            Stream.Duplex(reader: Reader(below: connection.reader, closes: self), writer: Writer(below: connection.writer, closes: self))
        }
    }

    extension Closes {
        struct Reader: ~Copyable, Sendable, Stream.Reader {
            var below: Stream.Memory.Reader

            let closes: Closes

            mutating func read(into output: inout OutputSpan<Byte>) async throws(Stream.Memory.Failure) -> Void? {
                try await below.read(into: &output)
            }

            consuming func close() async {
                closes.counts.withLock { $0.readers += 1 }
                await below.close()
            }
        }

        struct Writer: ~Copyable, Sendable, Stream.Writer {
            var below: Stream.Memory.Writer

            let closes: Closes

            mutating func write(_ bytes: Span<Byte>) async throws(Stream.Memory.Failure) {
                try await below.write(bytes)
            }

            consuming func finish(_ bytes: Span<Byte>, _ end: Void) async throws(Stream.Memory.Failure) {
                closes.counts.withLock { $0.writers += 1 }
                try await below.finish(bytes, end)
            }

            consuming func close() async {
                closes.counts.withLock { $0.writers += 1 }
                await below.close()
            }
        }
    }
#endif
