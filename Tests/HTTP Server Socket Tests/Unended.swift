#if Socket && !os(Windows)
    import Byte
    import Stream
    import Stream_Test_Support

    struct Unended: ~Copyable, Sendable, Stream.Writer {
        var below: Stream.Memory.Writer

        mutating func write(_ bytes: Span<Byte>) async throws(Stream.Memory.Failure) {
            try await below.write(bytes)
        }

        consuming func finish(_ bytes: Span<Byte>, _ end: Void) async throws(Stream.Memory.Failure) {
            throw .closed
        }

        consuming func close() async {
            await below.close()
        }
    }
#endif
