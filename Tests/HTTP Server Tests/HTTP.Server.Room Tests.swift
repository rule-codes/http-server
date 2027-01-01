import Async
import Byte
import Cardinal
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Standard_Library_Extensions_Test_Support
import Testing

@Suite(.hang) struct `HTTP.Server.Room Tests` {
    static var parts: AsyncStream<[Byte]> {
        AsyncStream { parts in
            parts.yield([Byte](utf8: "answer"))
            parts.finish()
        }
    }

    @Test func `an entry past the room's width is turned away once its patience ends`() async {
        let room = HTTP.Server.Room(width: 1, patience: .milliseconds(1))
        var place = await room.enter()
        #expect(place != nil)
        #expect(await room.enter() == nil)
        place = nil
        #expect(await room.enter() != nil)
    }

    @Test func `an answer holds its place until it is let go, and reads whole`() async throws {
        let room = HTTP.Server.Room(width: 1, patience: .milliseconds(1))
        var answer: HTTP.Server.Answer.Chunks?
        do {
            let place = try #require(await room.enter())
            answer = HTTP.Server.Answer.Chunks(Self.parts).holding(place)
        }
        #expect(await room.enter() == nil)
        var bytes: [Byte] = []
        if let answer {
            for try await part in answer { bytes += part }
        }
        #expect(bytes == [Byte](utf8: "answer"))
        answer = nil
        #expect(await room.enter() != nil)
    }

    @Test func `the refusal of a crowded room says when to ask again and is not stored`() {
        let refusal = HTTP.Server.Room.crowded
        #expect(refusal.status == .serviceUnavailable)
        #expect(refusal.headers[.init(unchecked: "Retry-After")].first?.text == "5")
        #expect(refusal.headers[.cacheControl].first?.text == "no-store")
    }
}
