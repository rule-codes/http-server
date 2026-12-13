import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Testing

@Suite
struct `Negotiation Tests` {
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
        #expect(HTTP.Server.Negotiation.prefers(json: jsonReq))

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
        #expect(!HTTP.Server.Negotiation.prefers(json: htmlReq))
    }
}
