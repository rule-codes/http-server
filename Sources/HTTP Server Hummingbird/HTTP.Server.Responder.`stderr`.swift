#if Hummingbird
    import Byte
    public import HTTP
    public import HTTP_Server
    import ISO_9945_Kernel_Terminal
    import Terminal

    extension HTTP.Server.Responder {
        public static let stderr: @Sendable (HTTP.Server.Event) -> Void = { event in
            do throws(ISO.`9945`.Kernel.IO.Write.Error) {
                try Terminal.Stream.stderr.write([Byte](utf8: "\(event)\n"))
            } catch {}
        }
    }
#endif
