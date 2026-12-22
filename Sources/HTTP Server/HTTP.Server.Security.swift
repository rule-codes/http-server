public import HTTP
public import IETF_RFC_6797
public import IETF_RFC_7034
public import IETF_RFC_9110
public import W3C_CSP3
public import W3C_Referrer_Policy
import WHATWG_Fetch
public import WHATWG_HTML
public import WHATWG_HTML_Cross_Origin_Opener_Policy

extension HTTP.Server {
    public struct Security: Sendable, Hashable {
        public var transport: IETF.RFC.`6797`.StrictTransportSecurity?

        public var content: W3C.CSP3.Policy

        public var referrer: W3C.ReferrerPolicy

        public var framing: IETF.RFC.`7034`.Frame.Options?

        public var opener: WHATWG.HTML.Opener.Policy?

        public init(
            transport: IETF.RFC.`6797`.StrictTransportSecurity? = Security.year,
            content: W3C.CSP3.Policy,
            referrer: W3C.ReferrerPolicy = .strictOriginWhenCrossOrigin,
            opener: WHATWG.HTML.Opener.Policy? = nil,
            framing: IETF.RFC.`7034`.Frame.Options? = nil
        ) {
            self.transport = transport
            self.content = content
            self.referrer = referrer
            self.framing = framing
            self.opener = opener
        }
    }
}

extension HTTP.Server.Security {
    public static let year = IETF.RFC.`6797`.StrictTransportSecurity(maxAge: 31_536_000)

    public static func baseline(
        transport: IETF.RFC.`6797`.StrictTransportSecurity? = Self.year
    ) -> Self {
        Self(
            transport: transport,
            content: W3C.CSP3.Policy(
                W3C.CSP3.Directive(.defaultSrc, sources: [.self]),
                W3C.CSP3.Directive(.objectSrc, sources: [.none]),
                W3C.CSP3.Directive(.baseURI, sources: [.self]),
                W3C.CSP3.Directive(.frameAncestors, sources: [.none]),
                W3C.CSP3.Directive(.formAction, sources: [.self])
            ),
            referrer: .strictOriginWhenCrossOrigin,
            opener: .init(.sameOrigin),
            framing: .forbidden
        )
    }

    public var fields: [IETF.RFC.`9110`.Field] {
        var fields: [IETF.RFC.`9110`.Field] = []
        fields.reserveCapacity(6)
        func add(_ name: String, _ value: String) {
            fields.append(IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: name), value: IETF.RFC.`9110`.Field.Value(unchecked: value)))
        }
        if let transport { add("Strict-Transport-Security", transport.headerValue) }
        add(WHATWG.Fetch.XContentTypeOptions.name, WHATWG.Fetch.XContentTypeOptions.nosniff.value)
        add(W3C.ReferrerPolicy.headerName, referrer.headerValue)
        add(W3C.CSP3.Header.name, content.serialized)
        if let framing { add(IETF.RFC.`7034`.Frame.Options.name, framing.value) }
        if let opener { add(WHATWG.HTML.Opener.Policy.field, opener.description) }
        return fields
    }
}
