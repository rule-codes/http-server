#if Socket && os(Linux)
    extension Garden {
        struct Difference {
            let input: String

            let references: [String]

            let section: String

            let reason: String
        }

        static let reviewed = "27 December 2026, the differences, by a Claude Code session that did not write them"

        static let differences: [Difference] = [
            Difference(
                input: #"GET /\nHTTP/1.1\r\n\r\n"#,
                references: ["nginx"],
                section: "RFC 9112 §3",
                reason: "A request line is a method, a target and a version separated by spaces; a line feed in place of the space ends the line early, which is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: whatever\r\nContent-Length: \r\n\r\n"#,
                references: ["go"],
                section: "RFC 9112 §6.3",
                reason: "An empty Content-Length is invalid, and a request with invalid framing is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nhost: whatever\r\ncontent-length: \r\n\r\n"#,
                references: ["go"],
                section: "RFC 9112 §6.3",
                reason: "An empty Content-Length is invalid, and a request with invalid framing is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: localhost\r\nContent-Length: \r\n\r\nGET / HTTP/1.1\r\nHost: localhost\r\n\r\n"#,
                references: ["go"],
                section: "RFC 9112 §6.3",
                reason: "An empty Content-Length is invalid: the request is refused and nothing behind it is read."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: a\r\nUseless:\n\nGET / HTTP/1.1\r\n\r\n"#,
                references: ["node", "apache"],
                section: "RFC 9112 §2.2",
                reason: "A recipient may take a single line feed as the end of a line; the second request has no Host and is refused (§3.2)."
            ),
            Difference(
                input: #"GET / HTTP/1.1\nHost: whatever\nConnection: close\n\n"#,
                references: ["node", "apache"],
                section: "RFC 9112 §2.2",
                reason: "A recipient may take a single line feed as the end of a line."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: a\r\nContent-Length\x85: 10\r\n\r\n0123456789"#,
                references: ["nginx"],
                section: "RFC 9110 §5.1",
                reason: "A field name is a token, and the byte 0x85 is no token character, so the request is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: fanout\r\nHeader\x85: value\r\n\r\n"#,
                references: ["nginx"],
                section: "RFC 9110 §5.1",
                reason: "A field name is a token, and the byte 0x85 is no token character, so the request is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: whatever\r\nTe\nst: test\r\nConnection: close\r\n\r\n"#,
                references: ["nginx"],
                section: "RFC 9112 §5",
                reason: "The line that the line feed ends has no colon and is no field line, so the request is refused."
            ),
            Difference(
                input: #"POST / HTTP/1.1\r\nHost: whatever\r\nTransfer-\r\nEncoding: chunked\r\nContent-Length: 5\r\n\r\n0\r\n\r\n"#,
                references: ["nginx"],
                section: "RFC 9112 §5",
                reason: "A field line without a colon is no field line, so the request is refused."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: whatever\r\nTransfer-Encoding: ,chunked\r\nContent-Length: 5\r\n\r\n0\r\n\r\n"#,
                references: ["apache"],
                section: "RFC 9112 §6.1",
                reason: "A request with both Transfer-Encoding and Content-Length may be smuggling, and is refused."
            ),
            Difference(
                input: #"POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"#,
                references: ["go", "apache"],
                section: "RFC 9112 §6.1",
                reason: "A request with both Transfer-Encoding and Content-Length may be smuggling, and is refused."
            ),
            Difference(
                input: #"POST / HTTP/1.1\r\nHost: whatever\r\nTransfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n"#,
                references: ["apache"],
                section: "RFC 9112 §6.1",
                reason: "The chunked coding is applied once, so a request that names it twice is refused."
            ),
            Difference(
                input: #"POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: ,chunked\r\n\r\n0\r\n\r\n"#,
                references: ["go", "nginx"],
                section: "RFC 9110 §5.6.1",
                reason: "A recipient ignores an empty element of a list, so the coding is chunked alone."
            ),
            Difference(
                input: #"GET / HTTP/1.1\r\nHost: whatever\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n\x00"#,
                references: ["go", "node", "apache"],
                section: "RFC 9112 §2.2",
                reason:
                    "The first request is answered, and the byte behind it, which no method holds, is refused at once. Go waits for the end of that line, node sends the refusal alone, and Apache sends nothing while the line is unfinished."
            ),
        ]
    }
#endif
