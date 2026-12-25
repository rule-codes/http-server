public import HTTP

extension HTTP.Server.Answer.Chunks {
    public struct Fields: OptionSet, Swift.Hashable, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }
    }
}

extension HTTP.Server.Answer.Chunks.Fields {
    public static let unbuffered = Self(rawValue: 1)

    public static let unstored = Self(rawValue: 2)

    public static let all: Self = [.unbuffered, .unstored]
}
