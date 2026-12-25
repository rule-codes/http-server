#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Stream

    extension HTTP.Server.Responder {
        struct Line<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>: ~Copyable, Sendable where Reader.End == Void, Writer.End == Void {
            var messages: Messages<Reader>
            var writer: Writer
        }
    }

    extension HTTP.Server.Responder.Line where Reader: ~Copyable, Writer: ~Copyable {
        consuming func close(by responder: HTTP.Server.Responder) async {
            await responder.end(writer, isWhole: true)
            await messages.surrender().close()
        }
    }
#endif
