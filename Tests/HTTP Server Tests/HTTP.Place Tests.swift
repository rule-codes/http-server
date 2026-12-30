import Byte
import HTTP
import HTTP_Place
import HTTP_Server
import IETF_RFC_1035
import IETF_RFC_9110
import Testing

@Suite
struct `HTTP.Place Tests` {
    static func domain() throws -> IETF.RFC.`1035`.Domain {
        try IETF.RFC.`1035`.Domain("example.com")
    }

    @Test
    func `a request's place is read from its Host field, without the port`() throws {
        func place(_ host: String?) throws -> HTTP.Place? {
            var headers = IETF.RFC.`9110`.Message.Headers()
            if let host {
                headers.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: host)))
            }
            let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: IETF.RFC.`9110`.Target(unchecked: "/"), headers: headers)
            return HTTP.Place(request, domain: try Self.domain())
        }
        #expect(try place("NL.localhost:8080") == .label("nl"))
        #expect(try place("example.com") == .root)
        #expect(try place("[::1]:8080") == nil)
        #expect(try place("a b") == nil)
        #expect(try place(nil) == nil)
    }
}
