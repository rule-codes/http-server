public import Byte
public import HTTP
public import IETF_RFC_9110

extension HTTP.Server.Room {
    public static let crowded = IETF.RFC.`9110`.Message.Response<[Byte]>(
        status: .serviceUnavailable,
        headers: [
            IETF.RFC.`9110`.Field(name: .init(unchecked: "Retry-After"), value: IETF.RFC.`9110`.Field.Value(unchecked: "\(again.components.seconds)")),
            IETF.RFC.`9110`.Field(name: .cacheControl, value: IETF.RFC.`9110`.Field.Value(unchecked: "no-store")),
        ],
        content: []
    )
}
