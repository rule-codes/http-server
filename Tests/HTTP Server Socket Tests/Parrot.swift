#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import Stream
    import Stream_Test_Support

    struct Parrot: HTTP.Server.Responder.Switch.Conversation {
        struct Broken: Swift.Error {}

        func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            over connection: consuming Stream.Duplex<Stream.Prefixed<Reader>, Writer>,
            until stop: HTTP.Server.Responder.Switch.Stop
        ) async throws(Broken) where Reader.End == Void, Writer.End == Void {
            var connection = connection
            while true {
                let heard: (bytes: [Byte], ended: Bool)
                do throws(Reader.Failure) {
                    heard = try await Stream.Laws.read(once: &connection.reader, maximum: 4_096)
                } catch {
                    throw Broken()
                }
                guard !heard.ended else { return }
                let bytes = heard.bytes
                do throws(Writer.Failure) {
                    try await connection.writer.write(bytes.span)
                } catch {
                    throw Broken()
                }
            }
        }
    }
#endif
