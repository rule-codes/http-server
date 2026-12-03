#if Hummingbird
    import HTTP
    import HTTP_Server
    import Hummingbird

    extension HTTP.Server.Responder {
        struct Received: Sendable {
            let answer: HTTP.Server.Answer
            let body: RequestBody
        }
    }
#endif
