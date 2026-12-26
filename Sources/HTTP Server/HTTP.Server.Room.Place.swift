internal import Async
internal import Async_Semaphore

extension HTTP.Server.Room {
    public final class Place: Sendable {
        let places: Async.Semaphore

        init(_ places: Async.Semaphore) {
            self.places = places
        }

        deinit {
            places.signal()
        }
    }
}
