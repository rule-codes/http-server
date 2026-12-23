#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server
    import Kernel
    import Kernel_Signal

    extension HTTP.Server.Responder {
        static func first(of signals: Kernel.Signal.Stream) async {
            var iterator = signals.makeAsyncIterator()
            _ = await iterator.next()
        }
    }
#endif
