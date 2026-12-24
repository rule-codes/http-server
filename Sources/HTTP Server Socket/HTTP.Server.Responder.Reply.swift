#if Socket && !os(Windows)
    public import HTTP
    public import HTTP_Server

    extension HTTP.Server.Responder {
        public enum Reply: Sendable {
            case answer(HTTP.Server.Answer)
            case switching(Switch)
        }
    }
#endif
