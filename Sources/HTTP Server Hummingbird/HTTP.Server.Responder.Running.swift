#if Hummingbird
    import HTTP
    import HTTP_Server
    import Synchronization

    extension HTTP.Server.Responder {
        final class Running: Sendable {
            let flag = Atomic<Bool>(false)
        }
    }
#endif
