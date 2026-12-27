import Byte
import HTTP
import HTTP_Server
import IETF_RFC_1035
import IETF_RFC_3986
import IETF_RFC_9110
import Testing

@Suite
struct `Place Tests` {
    static func domain() throws -> IETF.RFC.`1035`.Domain {
        try IETF.RFC.`1035`.Domain("example.com")
    }

    static func place(_ name: String, first: String? = nil) throws -> HTTP.Server.Place? {
        HTTP.Server.Place(host: .registeredName(name), domain: try domain(), first: first)
    }

    @Test
    func `the domain and localhost are the root, and one label in front is that label`() throws {
        #expect(try Self.place("example.com") == .root)
        #expect(try Self.place("Example.COM") == .root)
        #expect(try Self.place("localhost") == .root)
        #expect(try Self.place("nl.example.com") == .label("nl"))
        #expect(try Self.place("NL.localhost") == .label("nl"))
    }

    @Test
    func `a host under another domain, or two labels deep, has no place`() throws {
        #expect(try Self.place("example.org") == nil)
        #expect(try Self.place("nl.example.org") == nil)
        #expect(try Self.place("a.nl.example.com") == nil)
        #expect(try Self.place(".example.com") == nil)
        let address = try IETF.RFC.`3986`.URI.Host("127.0.0.1")
        #expect(HTTP.Server.Place(host: address, domain: try Self.domain()) == nil)
    }

    @Test
    func `with a first label the place is read after it`() throws {
        #expect(try Self.place("feed.example.com", first: "feed") == .root)
        #expect(try Self.place("feed.localhost", first: "feed") == .root)
        #expect(try Self.place("feed.nl.example.com", first: "feed") == .label("nl"))
        #expect(try Self.place("feed.nl.localhost", first: "feed") == .label("nl"))
        #expect(try Self.place("feed.nl.example.org", first: "feed") == nil)
        #expect(try Self.place("nl.example.com", first: "feed") == nil)
        #expect(try Self.place("example.com", first: "feed") == nil)
    }

    @Test
    func `a request's place is read from its Host field, without the port`() throws {
        func place(_ host: String?) throws -> HTTP.Server.Place? {
            var headers = IETF.RFC.`9110`.Message.Headers()
            if let host {
                headers.append(IETF.RFC.`9110`.Field(name: .host, value: IETF.RFC.`9110`.Field.Value(unchecked: host)))
            }
            let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: IETF.RFC.`9110`.Target(unchecked: "/"), headers: headers)
            return HTTP.Server.Place(request, domain: try Self.domain())
        }
        #expect(try place("NL.localhost:8080") == .label("nl"))
        #expect(try place("example.com") == .root)
        #expect(try place("[::1]:8080") == nil)
        #expect(try place("a b") == nil)
        #expect(try place(nil) == nil)
    }
}
