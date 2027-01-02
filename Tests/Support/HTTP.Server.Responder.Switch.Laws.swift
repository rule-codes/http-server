#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import HTTP_Server_Socket
    internal import Stream_Test_Support

    extension HTTP.Server.Responder.Switch {
        public enum Laws {}
    }

    extension HTTP.Server.Responder.Switch.Laws {
        public static func ends(_ conversation: some HTTP.Server.Responder.Switch.Conversation) async -> Bool {
            let near = orphaned()
            let connection = Stream.Duplex(reader: Stream.Prefixed([], near.reader), writer: near.writer)
            await converse(conversation, over: connection)
            return true
        }

        private static func orphaned() -> Stream.Memory.Duplex {
            let ends = Stream.Memory.pair()
            return ends.second
        }

        private static func converse<Conversation: HTTP.Server.Responder.Switch.Conversation>(
            _ conversation: Conversation,
            over connection: consuming Stream.Duplex<Stream.Prefixed<Stream.Memory.Reader>, Stream.Memory.Writer>
        ) async {
            do throws(Conversation.Failure) {
                try await conversation.converse(over: connection, until: AsyncStream { _ in })
            } catch {}
        }
    }
#endif
