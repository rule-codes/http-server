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
}
