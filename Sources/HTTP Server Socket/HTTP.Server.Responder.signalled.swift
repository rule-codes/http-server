#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Kernel
    import Kernel_Signal

    extension HTTP.Server.Responder {
        static func signalled() async -> Result<Void, HTTP.Server.Responder.Error> {
            do throws(Kernel.Signal.Termination.Error) {
                _ = try await Kernel.Signal.Termination.wait()
                return .success(())
            } catch {
                return .failure(.failed("\(error)"))
            }
        }
    }
#endif
