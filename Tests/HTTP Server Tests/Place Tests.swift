import HTTP
import HTTP_Server
import IETF_RFC_1035
import IETF_RFC_3986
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
}
