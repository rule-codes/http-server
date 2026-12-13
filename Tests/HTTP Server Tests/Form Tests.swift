import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Testing

@Suite
struct `Form Tests` {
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
