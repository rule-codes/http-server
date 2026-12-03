public import HTTP
public import HTTP_Server
public import IETF_RFC_7034
public import RFC_6797
public import RFC_9110
public import W3C_CSP3
public import W3C_Referrer_Policy
import WHATWG_Fetch
public import WHATWG_HTML_Cross_Origin_Opener_Policy
public import WHATWG_HTML_Shared

extension HTTP.Server.Site {
    /// The security fields of every answer. `X-Content-Type-Options: nosniff` is always sent; each other field is a
    /// value, and a site leaves out the ones it does not want.
    public struct Security: Sendable, Hashable {
        /// Strict-Transport-Security (RFC 6797). Nil on a site served over plain HTTP, such as localhost.
        public var transport: IETF.RFC.`6797`.StrictTransportSecurity?

        /// Content-Security-Policy (W3C CSP Level 3).
        public var content: W3C.CSP3.Policy

        /// Referrer-Policy (W3C Referrer Policy).
        public var referrer: W3C.ReferrerPolicy

        /// X-Frame-Options (RFC 7034), for browsers that do not read `frame-ancestors`.
        public var framing: IETF.RFC.`7034`.Frame.Options?

        /// Cross-Origin-Opener-Policy (WHATWG HTML).
        public var opener: WHATWG.HTML.Opener.Policy?

        public init(
            transport: IETF.RFC.`6797`.StrictTransportSecurity? = Security.year,
            content: W3C.CSP3.Policy,
            referrer: W3C.ReferrerPolicy = .strictOriginWhenCrossOrigin,
            framing: IETF.RFC.`7034`.Frame.Options? = nil,
            opener: WHATWG.HTML.Opener.Policy? = nil
        ) {
            self.transport = transport
            self.content = content
            self.referrer = referrer
            self.framing = framing
            self.opener = opener
        }
    }
}

extension HTTP.Server.Site.Security {
    /// HTTPS only, for a year, this host alone.
    public static let year = IETF.RFC.`6797`.StrictTransportSecurity(maxAge: 31_536_000)

    /// The fields in the order they are sent.
    public var fields: [IETF.RFC.`9110`.Field] {
        var fields: [(String, String)] = []
        if let transport { fields.append(("Strict-Transport-Security", transport.headerValue)) }
        fields.append((WHATWG.Fetch.XContentTypeOptions.name, WHATWG.Fetch.XContentTypeOptions.nosniff.value))
        fields.append((W3C.ReferrerPolicy.headerName, referrer.headerValue))
        fields.append((W3C.CSP3.Header.name, content.serialized))
        if let framing { fields.append((IETF.RFC.`7034`.Frame.Options.name, framing.value)) }
        if let opener { fields.append((WHATWG.HTML.Opener.Policy.field, opener.description)) }
        return fields.map {
            IETF.RFC.`9110`.Field(name: IETF.RFC.`9110`.Field.Name(unchecked: $0.0), value: IETF.RFC.`9110`.Field.Value(unchecked: $0.1))
        }
    }
}
