#if Socket && !os(Windows)
    extension Requirement {
        private static let start = "GET / HTTP/1.1\r\nHost: localhost\r\n"
        private static let close = "Connection: close\r\n"
        private static let last = start + close + "\r\n"
        private static let post = "POST / HTTP/1.1\r\nHost: localhost\r\n"
        private static let coded = post + "Transfer-Encoding: chunked\r\n\r\n"
        private static let closing = post + close + "Transfer-Encoding: chunked\r\n\r\n"

        var exchanges: [Exchange] {
            switch self {
            case .octets:
                [
                    .reached(Self.start + Self.close + "X-Text: \u{FF}é\r\n\r\n"),
                    .refused("G\u{C9}T / HTTP/1.1\r\nHost: localhost\r\n\r\n"),
                    .refused(Self.start + "X-\u{C9}: a\r\n\r\n"),
                ]

            case .bareReturn:
                [
                    .refused("GET / HTTP/1.1\rHost: localhost\r\n\r\n"),
                    .refused("GET /a\rb HTTP/1.1\r\nHost: localhost\r\n\r\n"),
                    .refused(Self.start + "X-Secret: a\rb\r\n\r\n"),
                    .refused(Self.start + "X-Se\rcret: a\r\n\r\n"),
                    .refused(Self.coded + "4\rX\r\nbody\r\n0\r\n\r\n"),
                    .refused(Self.coded + "4;a=\rb\r\nbody\r\n0\r\n\r\n"),
                    .refused(Self.coded + "4\r\nbody\rX0\r\n\r\n"),
                    .refused(Self.coded + "0\r\nX-Secret: a\rb\r\n\r\n"),
                ]

            case .spaceBeforeFields:
                [
                    .refused("GET / HTTP/1.1\r\n Host: localhost\r\n\r\n"),
                    .refused("GET / HTTP/1.1\r\n\tX-Secret: a\r\nHost: localhost\r\n\r\n"),
                ]

            case .longTarget:
                [.refused("GET /" + Swift.String(repeating: "a", count: 9000) + " HTTP/1.1\r\nHost: localhost\r\n\r\n", 414)]

            case .host:
                [
                    .refused("GET / HTTP/1.1\r\n\r\n"),
                    .refused("GET http://example.com/ HTTP/1.1\r\n\r\n"),
                    .refused("POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\nbody"),
                    .refused(Self.start + "Host: localhost\r\n\r\n"),
                    .refused(Self.start + "Host: example.com\r\n\r\n"),
                    .refused("GET / HTTP/1.0\r\nHost: localhost\r\nHost: example.com\r\n\r\n"),
                    .refused("GET / HTTP/1.1\r\nHost: user@localhost\r\n\r\n"),
                    .refused("GET / HTTP/1.1\r\nHost: local host\r\n\r\n"),
                    .refused("GET / HTTP/1.1\r\nHost: localhost:http\r\n\r\n"),
                    .reached("GET / HTTP/1.1\r\nHost:\r\nConnection: close\r\n\r\n", "||"),
                    .reached("GET / HTTP/1.1\r\nHost: [::1]:8080\r\nConnection: close\r\n\r\n", "[::1]:8080||"),
                    .reached("GET / HTTP/1.0\r\n\r\n", "||"),
                ]

            case .absoluteHost:
                [
                    .reached("GET http://example.com:8080/a HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", "example.com:8080||"),
                    .reached("GET http://user@example.com/a HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", "example.com||"),
                ]

            case .absoluteForm:
                [.reached("GET http://localhost/a HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")]

            case .spaceBeforeColon:
                [
                    .refused("GET / HTTP/1.1\r\nHost : localhost\r\n\r\n"),
                    .refused(Self.start + "X-Secret\t: a\r\n\r\n"),
                    .refused(Self.coded + "0\r\nX-Secret : a\r\n\r\n"),
                ]

            case .foldedLine:
                [
                    .refused(Self.start + "X-Secret: a\r\n b\r\n\r\n"),
                    .refused(Self.start + "X-Secret: a\r\n\tb\r\n\r\n"),
                    .refused(Self.coded + "0\r\nX-Secret: a\r\n b\r\n\r\n"),
                ]

            case .chunked:
                [.reached(Self.closing + "4\r\nbody\r\nA\r\n of a post\r\n0\r\n\r\n", "localhost|body of a post|")]

            case .oldCoding:
                [
                    .refused("POST / HTTP/1.0\r\nHost: localhost\r\nConnection: keep-alive\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n" + Self.last)
                ]

            case .codingWithLength:
                [.refused(Self.post + "Content-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n" + Self.last)]

            case .chunkedNotFinal:
                [
                    .refused(Self.post + "Transfer-Encoding: gzip\r\n\r\nsecret"),
                    .refused(Self.post + "Transfer-Encoding: chunked, gzip\r\n\r\nsecret"),
                    .refused(Self.post + "Transfer-Encoding: chunked, chunked\r\n\r\n0\r\n\r\n"),
                    .refused(Self.post + "Transfer-Encoding: chunked identity\r\n\r\n0\r\n\r\n"),
                    .refused(Self.post + "Transfer-Encoding:\r\n\r\n"),
                ]

            case .invalidLength:
                [
                    .refused(Self.post + "Content-Length: secret\r\n\r\n"),
                    .refused(Self.post + "Content-Length: +4\r\n\r\nbody"),
                    .refused(Self.post + "Content-Length: -4\r\n\r\nbody"),
                    .refused(Self.post + "Content-Length: 4, 5\r\n\r\nbody"),
                    .refused(Self.post + "Content-Length: 4\r\nContent-Length: 5\r\n\r\nbody"),
                    .reached(Self.post + Self.close + "Content-Length: 4, 4\r\n\r\nbody", "localhost|body|"),
                    .reached(Self.post + Self.close + "Content-Length: 4\r\nContent-Length: 4\r\n\r\nbody", "localhost|body|"),
                ]

            case .incomplete:
                [
                    Self.post + "Content-Length: 10\r\n\r\nhalf",
                    Self.coded + "4\r\nha",
                    "GET / HTTP/1.1\r\nHost: loc",
                ].map { Exchange(sent: $0, answers: [.init(status: 400, content: "")], end: .client) }
                    + [
                        Self.post + "Content-Length: 10\r\n\r\nhalf",
                        Self.coded + "4\r\nhalf\r\n",
                    ].map { Exchange(sent: $0, answers: [.init(status: 408, content: "")], end: .silence) }

            case .largeNumber:
                [
                    .refused(Self.coded + "10000000000000000\r\n"),
                    .refused(Self.coded + Swift.String(repeating: "f", count: 64) + "\r\n"),
                    .refused(Self.post + "Content-Length: 99999999999999999999999999\r\n\r\n"),
                ]

            case .chunkExtension:
                [.reached(Self.closing + "4;unknown=1;other;q=\"a b\"\r\nbody\r\n0;last\r\n\r\n", "localhost|body|")]

            case .trailer:
                [
                    .reached(
                        Self.closing + "4\r\nbody\r\n0\r\nHost: elsewhere\r\nConnection: keep-alive\r\nContent-Length: 90\r\n\r\n",
                        "localhost|body|"
                    )
                ]

            case .unreadBody:
                [
                    Exchange(
                        sent: Self.post + "Content-Length: \(Self.last.utf8.count)\r\n\r\n" + Self.last + Self.last,
                        answers: [.init(status: 200, content: "localhost||"), .init(status: 200, content: "localhost||")],
                        isRead: false
                    ),
                    Exchange(
                        sent: Self.post + "Content-Length: 200000\r\n\r\n" + Swift.String(repeating: Self.last, count: 4_000),
                        answers: [.init(status: 200, content: "localhost||")],
                        isRead: false
                    ),
                    Exchange(
                        sent: Self.post + "Content-Length: \(Self.last.utf8.count * 3)\r\n\r\n" + Swift.String(repeating: Self.last, count: 3) + Self.last,
                        answers: [.init(status: 413, content: ""), .init(status: 200, content: "localhost||")]
                    ),
                ]

            case .closeReceived:
                [
                    .reached(Self.last + Self.start + "\r\n"),
                    .reached(Self.post + Self.close + "Content-Length: 4\r\n\r\nbody" + Self.last, "localhost|body|"),
                ]

            case .closeSent:
                [
                    .reached("GET /closing HTTP/1.1\r\nHost: localhost\r\n\r\n" + Self.last),
                    .reached("GET / HTTP/1.0\r\n\r\n" + Self.last, "||"),
                    .refused("GET / HTTP/1.1\r\n\r\n" + Self.last),
                ]
            }
        }
    }
#endif
