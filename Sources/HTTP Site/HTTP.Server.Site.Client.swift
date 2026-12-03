public import HTTP
public import HTTP_Server
public import RFC_9110

extension HTTP.Server.Site {
    /// The client's address as the one proxy in front of the site saw it: the last entry of the last
    /// `X-Forwarded-For` field. Earlier entries are the client's own word and are not trusted.
    public static func client(_ headers: IETF.RFC.`9110`.Message.Headers) -> String? {
        var last: Substring?
        for value in headers[forwarded] {
            if let entry = value.rawValue.split(separator: ",").last { last = entry }
        }
        guard let last else { return nil }
        let client = String(last.filter { $0 != " " && $0 != "\t" })
        return client.isEmpty ? nil : client
    }

    static let forwarded = IETF.RFC.`9110`.Field.Name(unchecked: "X-Forwarded-For")
}
