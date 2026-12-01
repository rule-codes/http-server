public import Byte
public import RFC_9110

extension IETF.RFC.`9110`.Message.Response where Content == [Byte] {

    public init(status: IETF.RFC.`9110`.Status, type: IETF.RFC.`9110`.MediaType, content: [Byte] = []) {
        self.init(
            status: status,
            headers: [IETF.RFC.`9110`.Field(name: .contentType, value: IETF.RFC.`9110`.Field.Value(unchecked: type.value))],
            content: content
        )
    }

    public init(text: String, status: IETF.RFC.`9110`.Status = .ok) {
        self.init(status: status, type: IETF.RFC.`9110`.MediaType("text", "plain", parameters: ["charset": "utf-8"]), content: [Byte](utf8: text))
    }

    public init(redirect location: String) {
        self.init(status: .seeOther, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }

    public init(moved location: String) {
        self.init(status: .permanentRedirect, headers: [IETF.RFC.`9110`.Field(name: .location, value: IETF.RFC.`9110`.Field.Value(unchecked: location))], content: [])
    }
}
