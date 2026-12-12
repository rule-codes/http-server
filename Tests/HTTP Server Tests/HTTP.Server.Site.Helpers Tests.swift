import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Testing

@Suite
struct `HTTP.Server.Site Helpers Tests` {

    @Test
    func `typed HTML and JSON responses set content type, noStore, and noIndex`() {
        let html = IETF.RFC.`9110`.Message.Response(html: "<h1>Hi</h1>").noStore().noIndex()
        #expect(html.status == .ok)
        #expect(html.headers[.contentType].first?.description == "text/html; charset=utf-8")
        #expect(html.headers[.cacheControl].first?.description == "no-store")
        #expect(html.headers[IETF.RFC.`9110`.Field.Name(unchecked: "X-Robots-Tag")].first?.description == "noindex")

        let json = IETF.RFC.`9110`.Message.Response(json: #"{"ok":true}"#, status: .created)
        #expect(json.status == .created)
        #expect(json.headers[.contentType].first?.description == "application/json; charset=utf-8")
    }

    @Test
    func `CSRF Origin check allows safe methods and matching origins and rejects mismatches`() {
        let allowed: Set<String> = ["https://rule.codes"]
        let getReq = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: IETF.RFC.`9110`.Target(unchecked: "/"))
        #expect(HTTP.Server.Origin.isAllowed(getReq, allowed: allowed))

        let postOk = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .post,
            target: IETF.RFC.`9110`.Target(unchecked: "/submit"),
            headers: [
                IETF.RFC.`9110`.Field(
                    name: IETF.RFC.`9110`.Field.Name(unchecked: "Origin"),
                    value: IETF.RFC.`9110`.Field.Value(unchecked: "https://rule.codes")
                )
            ]
        )
        #expect(HTTP.Server.Origin.isAllowed(postOk, allowed: allowed))

        let postBad = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .post,
            target: IETF.RFC.`9110`.Target(unchecked: "/submit"),
            headers: [
                IETF.RFC.`9110`.Field(
                    name: IETF.RFC.`9110`.Field.Name(unchecked: "Origin"),
                    value: IETF.RFC.`9110`.Field.Value(unchecked: "https://evil.example")
                )
            ]
        )
        #expect(!HTTP.Server.Origin.isAllowed(postBad, allowed: allowed))
    }

    @Test
    func `content negotiation prefers JSON when Accept ranks application/json higher`() {
        let jsonReq = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .get,
            target: IETF.RFC.`9110`.Target(unchecked: "/"),
            headers: [
                IETF.RFC.`9110`.Field(
                    name: .accept,
                    value: IETF.RFC.`9110`.Field.Value(unchecked: "application/json, text/html;q=0.5")
                )
            ]
        )
        #expect(HTTP.Server.Negotiation.prefersJSON(jsonReq))

        let htmlReq = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .get,
            target: IETF.RFC.`9110`.Target(unchecked: "/"),
            headers: [
                IETF.RFC.`9110`.Field(
                    name: .accept,
                    value: IETF.RFC.`9110`.Field.Value(unchecked: "text/html, application/json;q=0.5")
                )
            ]
        )
        #expect(!HTTP.Server.Negotiation.prefersJSON(htmlReq))
    }

    @Test
    func `form decoding decodes plus and percent-encoded UTF-8`() {
        let bytes = [Byte](utf8: "name=Coen+ten+Thije&email=coen%40rule.codes")
        let fields = HTTP.Server.Form.fields(from: bytes)
        #expect(fields["name"] == "Coen ten Thije")
        #expect(fields["email"] == "coen@rule.codes")
    }

    @Test
    func `form pairs keep their order, skip empty pairs and take a name without a value`() {
        let pairs = HTTP.Server.Form.pairs(from: [Byte](utf8: "&a=%C3%A9&&flag&b=1%2&c=%41"))
        #expect(pairs.map(\.name) == ["a", "flag", "b", "c"])
        #expect(pairs.map(\.value) == ["é", "", "1%2", "A"])
    }
}
