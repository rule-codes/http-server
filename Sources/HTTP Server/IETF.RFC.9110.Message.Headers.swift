import IETF_RFC_9110

extension IETF.RFC.`9110`.Message.Headers {
    package func first(_ name: IETF.RFC.`9110`.Field.Name) -> IETF.RFC.`9110`.Field.Value? {
        first { $0.name == name }?.value
    }
}
