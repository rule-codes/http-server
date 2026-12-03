import HTTP
import HTTP_Server
import HTTP_Site
import RFC_3986
import Testing

@Suite
struct `Place Tests` {
    static func place(_ name: String, first: String? = nil) -> HTTP.Server.Site.Place? {
        HTTP.Server.Site.Place(host: .registeredName(name), domain: "example.com", first: first)
    }

    @Test
    func `the domain and localhost are the root, and one label in front is that label`() {
        #expect(Self.place("example.com") == .root)
        #expect(Self.place("Example.COM") == .root)
        #expect(Self.place("localhost") == .root)
        #expect(Self.place("nl.example.com") == .label("nl"))
        #expect(Self.place("NL.localhost") == .label("nl"))
    }

    @Test
    func `a host under another domain, or two labels deep, has no place`() throws {
        #expect(Self.place("example.org") == nil)
        #expect(Self.place("nl.example.org") == nil)
        #expect(Self.place("a.nl.example.com") == nil)
        #expect(Self.place(".example.com") == nil)
        let address = try #require(try? IETF.RFC.`3986`.URI.Host("127.0.0.1"))
        #expect(HTTP.Server.Site.Place(host: address, domain: "example.com") == nil)
    }

    @Test
    func `with a first label the place is read after it`() {
        #expect(Self.place("feed.example.com", first: "feed") == .root)
        #expect(Self.place("feed.localhost", first: "feed") == .root)
        #expect(Self.place("feed.nl.example.com", first: "feed") == .label("nl"))
        #expect(Self.place("feed.nl.localhost", first: "feed") == .label("nl"))
        #expect(Self.place("feed.nl.example.org", first: "feed") == nil)
        #expect(Self.place("nl.example.com", first: "feed") == nil)
        #expect(Self.place("example.com", first: "feed") == nil)
    }
}
