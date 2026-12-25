#if Socket && os(Linux)
    import Byte
    import Glibc
    import HTTP
    import HTTP_Server
    import IETF_RFC_9110

    enum Garden {
        static let ports: [(name: String, port: Int)] = [("go", 8081), ("node", 8082), ("nginx", 8083), ("apache", 8084)]

        struct Request: Equatable, CustomStringConvertible {
            let method: [UInt8]

            let target: [UInt8]

            let body: [UInt8]

            let fields: [String]

            var description: String {
                "\(Garden.shown(method)) \(Garden.shown(target)) body \(Garden.shown(body)) \(fields)"
            }
        }

        enum Outcome: Equatable, CustomStringConvertible {
            case read(Request)
            case refused
            case failed

            var description: String {
                switch self {
                case .read(let request): "read \(request)"
                case .refused: "refused"
                case .failed: "answered 500"
                }
            }
        }

        static func shown(_ bytes: [UInt8]) -> String {
            var text = ""
            for byte in bytes {
                switch byte {
                case 0x20...0x7E: text.append(Character(UnicodeScalar(byte)))
                case 0x0D: text += "\\r"
                case 0x0A: text += "\\n"
                default: text += "\\x" + hexadecimal(byte)
                }
            }
            return text
        }

        static func hexadecimal(_ byte: UInt8) -> String {
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }

        static func hex(_ bytes: some Swift.Sequence<UInt8>) -> String {
            bytes.map(hexadecimal).joined()
        }

        static func unhex(_ text: some StringProtocol) -> [UInt8] {
            var bytes: [UInt8] = []
            var rest = Substring(text)
            while rest.count >= 2 {
                if let byte = UInt8(rest.prefix(2), radix: 16) { bytes.append(byte) }
                rest = rest.dropFirst(2)
            }
            return bytes
        }

        static func answer(_ request: IETF.RFC.`9110`.Message.Request<[Byte]>) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
            var lines = [
                "garden",
                hex(request.method.description.utf8),
                hex((request.target.reference ?? authority(of: request.target)).utf8),
                hex((request.content ?? []).map(\.bitPattern)),
            ]
            for field in request.headers {
                lines.append(hex(field.name.description.utf8) + " " + hex(field.value.bytes.map(\.bitPattern)))
            }
            return IETF.RFC.`9110`.Message.Response(status: .ok, content: [Byte](utf8: lines.joined(separator: "\n")))
        }

        private static func authority(of target: IETF.RFC.`9110`.Target) -> String {
            if case .authority(let authority) = target { return "\(authority)" }
            return "*"
        }

        static func unescaped(_ text: some StringProtocol) -> [UInt8] {
            var bytes: [UInt8] = []
            var rest = Array(text.utf8)[...]
            while let byte = rest.popFirst() {
                if byte == UInt8(ascii: "`"), rest.starts(with: " `".utf8) {
                    rest = rest.dropFirst(2)
                    continue
                }
                guard byte == UInt8(ascii: "\\"), let next = rest.popFirst() else {
                    bytes.append(byte)
                    continue
                }
                switch next {
                case UInt8(ascii: "r"): bytes.append(0x0D)
                case UInt8(ascii: "n"): bytes.append(0x0A)
                case UInt8(ascii: "t"): bytes.append(0x09)

                case UInt8(ascii: "x"):
                    bytes += unhex(String(decoding: rest.prefix(2), as: UTF8.self))
                    rest = rest.dropFirst(2)

                default: bytes.append(next)
                }
            }
            return bytes
        }

        static func inputs(in trophies: String) -> [String] {
            var seen: Set<String> = []
            var inputs: [String] = []
            for line in trophies.split(separator: "\n") {
                let line = line.drop { $0 == " " }
                guard line.hasPrefix("- Payload: `"), line.hasSuffix("`") else { continue }
                let payload = String(line.dropFirst("- Payload: `".count).dropLast())
                guard !payload.hasPrefix("PRI "), seen.insert(payload).inserted else { continue }
                inputs.append(payload)
            }
            return inputs
        }

        static func contents(of path: String) -> String? {
            guard let file = unsafe fopen(path, "r") else { return nil }
            defer { _ = unsafe fclose(file) }
            var contents: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = buffer.withUnsafeMutableBytes { unsafe fread($0.baseAddress, 1, $0.count, file) }
                guard count > 0 else { break }
                contents += buffer[..<count]
            }
            return String(decoding: contents, as: UTF8.self)
        }

        static func exchange(_ payload: [UInt8], port: Int) async -> [Outcome]? {
            guard let client = Client(port: port) else { return nil }
            defer { client.close() }
            var sent = 0
            while sent < payload.count {
                let count = payload[sent...].withUnsafeBytes { unsafe send(client.descriptor, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
                guard count > 0 else { break }
                sent += count
            }
            var received: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 4096)
            let clock = ContinuousClock()
            var latest = clock.now
            while clock.now - latest < .seconds(1) {
                let count = buffer.withUnsafeMutableBytes { unsafe recv(client.descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                if count > 0 {
                    received += buffer[..<count]
                    latest = clock.now
                } else if count == 0 || (errno != EAGAIN && errno != EWOULDBLOCK) {
                    break
                } else {
                    do {
                        try await clock.sleep(for: .milliseconds(10))
                    } catch {
                        break
                    }
                }
            }
            return outcomes(of: received[...])
        }

        static func outcomes(of stream: ArraySlice<UInt8>) -> [Outcome] {
            var rest = stream
            var outcomes: [Outcome] = []
            while !rest.isEmpty {
                guard rest.starts(with: "HTTP/".utf8) else {
                    if let request = request(in: rest) { outcomes.append(.read(request)) }
                    break
                }
                let status = line(&rest).split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
                var length: Int?
                var isChunked = false
                while true {
                    let field = line(&rest).lowercased()
                    if field.isEmpty { break }
                    if field.hasPrefix("content-length:") { length = Int(field.split(separator: ":")[1].filter { $0 != " " }) }
                    if field.hasPrefix("transfer-encoding:"), field.contains("chunked") { isChunked = true }
                }
                guard status >= 200 else { continue }
                var content: [UInt8] = []
                if isChunked {
                    while let size = Int(line(&rest).prefix { $0 != ";" }, radix: 16), size > 0 {
                        content += rest.prefix(size)
                        rest = rest.dropFirst(size + 2)
                    }
                    _ = line(&rest)
                } else {
                    content = Array(rest.prefix(length ?? rest.count))
                    rest = rest.dropFirst(content.count)
                }
                guard status == 200, let request = request(in: content[...]) else {
                    outcomes.append(status == 500 ? .failed : .refused)
                    break
                }
                outcomes.append(.read(request))
            }
            return outcomes
        }

        private static func line(_ rest: inout ArraySlice<UInt8>) -> String {
            let end = rest.firstIndex(of: 0x0A) ?? rest.endIndex
            var line = rest[rest.startIndex..<end]
            rest = rest[min(end + 1, rest.endIndex)...]
            if line.last == 0x0D { line = line.dropLast() }
            return String(decoding: line, as: UTF8.self)
        }

        private static func request(in content: ArraySlice<UInt8>) -> Request? {
            let lines = String(decoding: content, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
            guard lines.count >= 4, lines[0] == "garden" else { return nil }
            var fields: [String: [String]] = [:]
            for line in lines.dropFirst(4) {
                let pair = line.split(separator: " ", omittingEmptySubsequences: false)
                guard pair.count == 2 else { continue }
                let name = shown(unhex(pair[0])).lowercased()
                guard !["content-length", "transfer-encoding", "connection", "keep-alive"].contains(name) else { continue }
                fields[name, default: []].append(shown(unhex(pair[1])))
            }
            return Request(
                method: unhex(lines[1]),
                target: unhex(lines[2]),
                body: unhex(lines[3]),
                fields: fields.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.joined(separator: ", "))" }
            )
        }
    }
#endif
