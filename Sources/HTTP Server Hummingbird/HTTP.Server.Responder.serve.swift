#if Hummingbird
    public import HTTP
    public import HTTP_Server
    import Hummingbird
    import Logging
    import NIOCore
    import Synchronization

    extension HTTP.Server.Responder {
        public func serve(host: String, port: Int) async throws(Error) {
            let running = Running()
            var logger = Logger(label: "HTTP Server Hummingbird")
            logger.logLevel = .error
            let application = Application(
                responder: self,
                configuration: ApplicationConfiguration(address: .hostname(host, port: port)),
                onServerRunning: { [log] channel in
                    running.flag.store(true, ordering: .sequentiallyConsistent)
                    log(.started(host: host, port: channel.localAddress?.port ?? port))
                },
                logger: logger
            )
            // swift-linter:disable:next do throws for typed catch
            // REASON: Application.runService throws untyped
            do {
                try await application.runService()
            } catch {
                if Task.isCancelled, running.flag.load(ordering: .sequentiallyConsistent) {
                    log(.stopped)
                    return
                }
                guard running.flag.load(ordering: .sequentiallyConsistent) else {
                    throw .unbound(host: host, port: port, reason: "\(error)")
                }
                throw .failed("\(error)")
            }
            log(.stopped)
        }
    }

    extension HTTP.Server.Responder {
        final class Running: Sendable {
            let flag = Atomic<Bool>(false)
        }
    }
#endif
