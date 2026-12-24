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
        let suffix = name.lastIndex(of: ".").map { String(name[name.index(after: $0)...]) } ?? ""
        guard let registered = IETF.RFC.`6838`.MediaType(extension: suffix),
            let type = Self(parsing: registered.description)
        else { return .octetStream }
        guard type.type == .text else { return type }
        return Self(parsing: registered.description + "; charset=utf-8") ?? type
    }
}
