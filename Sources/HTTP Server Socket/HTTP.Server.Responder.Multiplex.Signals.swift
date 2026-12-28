#if Socket && !os(Windows)
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Responder.Multiplex {
        struct Signals {
            var first: Signal?
            var rest: [Signal] = []
        }
    }

    extension HTTP.Server.Responder.Multiplex.Signals {
        mutating func append(_ signal: HTTP.Server.Responder.Multiplex.Signal) {
            if first == nil { first = signal } else { rest.append(signal) }
        }

        func send() {
            first?.send()
            for signal in rest { signal.send() }
        }
    }
#endif
