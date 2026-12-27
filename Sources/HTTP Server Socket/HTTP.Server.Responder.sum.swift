#if Socket && !os(Windows)
    import Addition
    import HTTP
    import HTTP_Server
    import Subtraction

    extension HTTP.Server.Responder {
        static func sum(_ first: Duration, _ second: Duration) -> Duration {
            Duration(attoseconds: Addition.saturating(first.attoseconds, second.attoseconds))
        }

        static func difference(_ first: Duration, _ second: Duration) -> Duration {
            Duration(attoseconds: Subtraction.saturating(first.attoseconds, second.attoseconds))
        }
    }
#endif
