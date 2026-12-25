import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Synchronization
import Testing

@Suite struct `HTTP.Server.Body Tests` {
    static func body(_ pieces: [String], then failure: HTTP.Server.Body.Error? = nil) -> HTTP.Server.Body {
        // SAFETY: the closure of the body is the one user of the pieces and holds the lock for one step.
        let left = Mutex(pieces[...])
        let trailer = IETF.RFC.`9110`.Field(name: .etag, value: IETF.RFC.`9110`.Field.Value(unchecked: "\"a\""))
        return HTTP.Server.Body(
            trailers: { left.withLock(\.isEmpty) ? [trailer] : nil },
            next: { () async throws(HTTP.Server.Body.Error) in
                if let piece = left.withLock({ $0.popFirst() }) { return [Byte](utf8: piece) }
                if let failure { throw failure }
                return nil
            }
        )
    }

    @Test
    func `a body gives its pieces in order and then its trailers`() async throws {
        let body = Self.body(["one", "two"])
        #expect(body.trailers == nil)
        var pieces: [[Byte]] = []
        for try await piece in body { pieces.append(piece) }
        #expect(pieces == [[Byte](utf8: "one"), [Byte](utf8: "two")])
        #expect(body.trailers?.count == 1)
    }

    @Test
    func `a body that states no trailers has none once it is read`() async throws {
        let body = HTTP.Server.Body(next: { () async throws(HTTP.Server.Body.Error) in nil })
        for try await _ in body {}
        #expect(body.trailers == nil)
    }

    @Test(arguments: [.tooLong(limit: 3), .broken, .cancelled, .closed] as [HTTP.Server.Body.Error])
    func `a body that fails throws its error after the pieces before it`(failure: HTTP.Server.Body.Error) async throws {
        var iterator = Self.body(["one"], then: failure).makeAsyncIterator()
        #expect(try await iterator.next() == [Byte](utf8: "one"))
        await #expect(throws: failure) { try await iterator.next() }
    }
}
