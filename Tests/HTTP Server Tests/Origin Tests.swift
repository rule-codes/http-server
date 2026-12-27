import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Testing

@Suite
struct `Origin Tests` {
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

    @Test(arguments: [
        ("https://rule.codes/page", true),
        ("https://evil.example/page", false),
        ("http://[", false),
    ])
    func `a post without an Origin is judged by the origin of its referer`(referer: String, allowed: Bool) {
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(
            method: .post,
            target: .init(unchecked: "/submit"),
            headers: [IETF.RFC.`9110`.Field(name: .referer, value: .init(unchecked: referer))]
        )
        #expect(HTTP.Server.Origin.isAllowed(request, allowed: ["https://rule.codes"]) == allowed)
    }

    @Test(arguments: [[], [IETF.RFC.`9110`.Field(name: .referer, value: .init(unchecked: "/page"))]])
    func `a post that names no origin at all is refused`(headers: [IETF.RFC.`9110`.Field]) {
        let request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .post, target: .init(unchecked: "/submit"), headers: .init(headers))
        #expect(!HTTP.Server.Origin.isAllowed(request, allowed: ["https://rule.codes", ""]))
    }
}
