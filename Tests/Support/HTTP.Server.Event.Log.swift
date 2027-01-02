#if Socket && !os(Windows)
    package import HTTP
    package import HTTP_Server
    package import HTTP_Server_Socket
    package import Synchronization

    extension HTTP.Server.Event {
        package final class Log: Sendable {
            // SAFETY: a Mutex, not an actor: it guards only short appends and reads of this record, none across an await; no atomic holds a collection.
            package let kept = Mutex<(events: [HTTP.Server.Event], watchers: [AsyncStream<Void>.Continuation])>(([], []))

            package var all: [HTTP.Server.Event] { kept.withLock { $0.events } }

            package func log(_ event: HTTP.Server.Event) {
                let watchers = kept.withLock { kept in
                    kept.events.append(event)
                    return kept.watchers
                }
                for watcher in watchers { watcher.yield() }
            }

            package func changes() -> AsyncStream<Void> {
                let (changes, watcher) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
                kept.withLock { $0.watchers.append(watcher) }
                watcher.yield()
                return changes
            }

            package func port() async throws(Unstarted) -> Int {
                for await _ in changes() {
                    for case .started(_, let port) in all { return port }
                }
                throw Unstarted()
            }

            package func holds(_ matches: (HTTP.Server.Event) -> Bool) async -> Bool {
                for await _ in changes() {
                    if all.contains(where: matches) { return true }
                }
                return false
            }

            package struct Unstarted: Swift.Error {}

            package init() {}
        }
    }
#endif
