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

extension IETF.RFC.`9110`.MediaType {
    public static func served(_ name: String) -> Self {
        guard let dot = name.lastIndex(of: "."), let type = Self(extension: String(name[dot...].dropFirst())) else { return .octetStream }
        return type.type == .text ? type.utf8 : type
    }
}
