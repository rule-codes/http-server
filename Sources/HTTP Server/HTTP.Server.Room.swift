internal import Async
internal import Async_Semaphore
public import Cardinal

extension HTTP.Server {
    public struct Room: Sendable {
        let places: Async.Semaphore
        let patience: Duration

        public init(width: Cardinal = Self.width, patience: Duration = Self.patience) {
            places = Async.Semaphore(capacity: width)
            self.patience = patience
        }
    }
}

extension HTTP.Server.Room {
    public static let width: Cardinal = 2

    public static let patience: Duration = .seconds(10)

    public static let again: Duration = .seconds(5)

    #if !hasFeature(Embedded)
        public func enter() async -> Place? {
            do throws(Async.Semaphore.Error) {
                try await places.wait(timeout: patience)
                return Place(places)
            } catch {
                return nil
            }
        }
    #endif
}
