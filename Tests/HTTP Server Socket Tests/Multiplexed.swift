#if Socket && !os(Windows)
    import Byte
    import Cardinal
    import HTTP
    import HTTP_Server
    import HTTP_Server_Socket
    import IETF_RFC_7541
    import IETF_RFC_9113
    import Stream
    import Stream_Test_Support

    typealias HTTP2 = IETF.RFC.`9113`

    struct Multiplexed: ~Copyable {
        var served: Served

        var engine: HTTP2.Connection

        var streams: [HTTP2.Stream.ID: Received] = [:]

        var goaway: HTTP2.Frame.Goaway?

        var pongs = 0

        var hasEnded = false

        var isGreedy = true
    }

    extension Multiplexed {
        struct Received {
            var heads: [[String: String]] = []

            var body: [Byte] = []

            var isWhole = false

            var reset: HTTP2.Error.Code?

            var text: String { String(decoding: body.map(\.bitPattern), as: UTF8.self) }

            var status: String? { heads.last { $0[":status"] != nil }?[":status"] }

            var isOver: Bool { isWhole || reset != nil }
        }

        init(
            by responder: HTTP.Server.Responder,
            below: some Sendable = (),
            settings: HTTP2.Settings = .init(),
            capacity: Cardinal = 65_536,
            counting closes: Closes = Closes()
        ) throws {
            self.served = Served(capacity: capacity) { await responder.converse(multiplexing: closes.counting($0), below: below) }
            self.engine = try HTTP2.Connection(role: .client, settings: settings)
        }

        mutating func ask(_ path: String, _ fields: [(String, String)] = []) async throws -> HTTP2.Stream.ID {
            try await ask("GET", path, fields)
        }

        mutating func ask(
            _ method: String,
            _ path: String,
            _ fields: [(String, String)] = [],
            end: HTTP2.Stream.End = .ended
        ) async throws -> HTTP2.Stream.ID {
            let named = [(":method", method), (":scheme", "https"), (":authority", "localhost"), (":path", path)] + fields
            return try await ask(named, end: end)
        }

        mutating func ask(_ fields: [(String, String)], end: HTTP2.Stream.End = .ended) async throws -> HTTP2.Stream.ID {
            let id = try engine.open(fields.map { .init(HTTP2.Field(name: $0.0, value: $0.1)) }, end: end)
            streams[id] = Received()
            try await flush()
            return id
        }

        mutating func send(_ text: String, on id: HTTP2.Stream.ID, end: HTTP2.Stream.End = .open) async throws {
            var bytes = [Byte](utf8: text)[...]
            try engine.send(&bytes, on: id, end: end)
            try await flush()
        }

        mutating func flush() async throws {
            let bytes = engine.takeOutput()
            guard !bytes.isEmpty, !hasEnded else { return }
            try await served.client.writer.write(bytes.span)
        }

        mutating func write(_ frames: HTTP2.Frame...) async throws {
            try await flush()
            var bytes: [Byte] = []
            for frame in frames { try HTTP2.Frame.Writer(maximum: .largest).write(frame, into: &bytes) }
            try await served.client.writer.write(bytes.span)
        }

        mutating func read(until isDone: (borrowing Multiplexed) -> Bool) async throws {
            var input: [Byte] = []
            while !isDone(self), !hasEnded {
                let next = try await Stream.Laws.read(once: &served.client.reader, maximum: 65_536)
                hasEnded = next.ended
                input += next.bytes
                var taken = 0
                while let step = try engine.receive(input.span.extracting(taken...), at: .zero) {
                    taken += step.count
                    if let event = step.event { try receive(event) }
                }
                input.removeFirst(taken)
                try await flush()
            }
        }

        mutating func answer(on id: HTTP2.Stream.ID) async throws -> Received {
            try await read { $0.streams[id]?.isOver ?? true }
            return streams[id] ?? Received()
        }

        mutating func settled() async throws {
            let opaque = HTTP2.Frame.Ping.Opaque(rawValue: 1)
            try engine.ping(opaque)
            try await flush()
            let old = pongs
            try await read { $0.pongs > old }
        }

        private mutating func receive(_ event: HTTP2.Connection.Event) throws {
            switch event {
            case .headers(let headers):
                let fields = headers.fields.map { HTTP2.Field($0) }
                streams[headers.stream]?.heads.append(Dictionary(fields.map { ($0.name, $0.value) }) { $0 + "|" + $1 })
                if headers.end == .ended { streams[headers.stream]?.isWhole = true }

            case .data(let data):
                streams[data.stream]?.body += data.bytes
                if data.end == .ended { streams[data.stream]?.isWhole = true }
                if isGreedy { try credit(data.size, on: data.stream) }

            case .reset(let reset): streams[reset.stream]?.reset = reset.code
            case .goaway(let goaway, _): self.goaway = goaway
            case .pong: pongs += 1
            case .promise, .refused, .settings, .acknowledged, .window, .priority, .unknown: break
            }
        }

        mutating func credit(_ count: Int, on id: HTTP2.Stream.ID) throws {
            guard let increment = HTTP2.Frame.Window.Increment(rawValue: UInt32(count)) else { return }
            try engine.credit(increment, on: id)
            try engine.credit(increment, on: .connection)
        }

        consuming func close() async {
            let task = served.task
            await served.client.close()
            await task.value
        }
    }
#endif
