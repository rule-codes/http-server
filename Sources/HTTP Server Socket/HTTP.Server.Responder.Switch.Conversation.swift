#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server
    public import Stream

    extension HTTP.Server.Responder.Switch {
        public protocol Conversation: Sendable {
            associatedtype Failure: Swift.Error

            func converse<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
                over connection: consuming Stream.Duplex<Stream.Prefixed<Reader>, Writer>,
                until stop: HTTP.Server.Responder.Switch.Stop
            ) async throws(Failure) where Reader.End == Void, Writer.End == Void
        }
    }

    extension HTTP.Server.Responder.Switch.Conversation {
        func isConversed<Reader: Stream.Reader & ~Copyable & Sendable, Writer: Stream.Writer & ~Copyable & Sendable>(
            over connection: consuming Stream.Duplex<Stream.Prefixed<Reader>, Writer>,
            until stop: HTTP.Server.Responder.Switch.Stop
        ) async -> Bool where Reader.End == Void, Writer.End == Void {
            do throws(Failure) {
                try await converse(over: connection, until: stop)
            } catch {
                return false
            }
            return true
        }
    }
#endif
