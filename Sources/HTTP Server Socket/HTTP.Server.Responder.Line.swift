#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Socket

    extension HTTP.Server.Responder {
        struct Line: ~Copyable, Sendable {
            var messages: Messages
            var writer: Socket.Writer
        }
    }

    extension HTTP.Server.Responder.Line {
        consuming func close() async {
            await writer.close()
            await messages.surrender().close()
        }
    }
#endif
