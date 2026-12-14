#if Test
    public import HTTP_Server
    public import Test

    extension Test::Test.Snapshot.Strategy where Value == HTTP.Server.Exchange, Format == Swift.String {
        public static var exchange: Self {
            exchange(redacting: HTTP.Server.Exchange.Redaction())
        }

        public static func exchange(redacting redaction: HTTP.Server.Exchange.Redaction) -> Self {
            Test::Test.Snapshot.Strategy<Swift.String, Swift.String>.lines.pullback { exchange in
                HTTP.Server.Exchange(exchange, redacting: redaction).description
            }
        }
    }
#endif
