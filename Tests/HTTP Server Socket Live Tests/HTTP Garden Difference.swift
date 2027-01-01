#if Socket && os(Linux)
    extension Garden {
        enum Difference: CaseIterable {
            case brokenRequestLine
            case emptyContentLength
            case fieldNameOutsideToken
            case fieldLineWithoutColon
            case codingAndLength
            case chunkedTwice
            case emptyListElement
            case octetBehindRequest
            case bareLineFeed
        }
    }

    extension Garden.Difference {
        init?(_ payload: [UInt8]) {
            let lines = payload.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
                .map { String(decoding: $0, as: UTF8.self).lowercased() }
            guard let difference = Self.allCases.first(where: { $0.holds(for: lines) }) else { return nil }
            self = difference
        }

        private func holds(for lines: [String]) -> Bool {
            let codings = lines.count { $0.hasPrefix("transfer-encoding:") }
            let fields = lines.dropFirst().prefix { !$0.isEmpty && $0 != "\r" }
            return switch self {
            case .brokenRequestLine: lines.first?.contains("http/") == false
            case .emptyContentLength: lines.contains("content-length: \r")
            case .fieldNameOutsideToken: fields.contains { !$0.prefix { $0 != ":" }.allSatisfy(\.isASCII) }
            case .fieldLineWithoutColon: fields.contains { !$0.contains(":") }
            case .codingAndLength: codings > 0 && lines.contains { $0.hasPrefix("content-length:") }
            case .chunkedTwice: codings > 1
            case .emptyListElement: lines.contains { $0.hasPrefix("transfer-encoding: ,") }
            case .octetBehindRequest: lines.last == "\0"
            case .bareLineFeed: lines.dropLast().contains { !$0.hasSuffix("\r") }
            }
        }
    }
#endif
