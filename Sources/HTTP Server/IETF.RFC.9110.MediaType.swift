import IANA_Media_Types
public import IETF_RFC_9110

extension IETF.RFC.`9110`.MediaType {

    public init?(parsing text: String) {
        do {
            self = try Self(text)
        } catch {
            return nil
        }
    }

    public var isTextual: Bool {
        type == .text || [Self.json.subtype, Self.xmlApp.subtype].contains { $0 == subtype || $0 == suffix }
    }
}
