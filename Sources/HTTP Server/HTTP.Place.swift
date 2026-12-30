public import HTTP
public import HTTP_Place
public import IETF_RFC_1035
import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Place {
    public init?<Content>(
        _ request: IETF.RFC.`9110`.Message.Request<Content>,
        domain: IETF.RFC.`1035`.Domain,
        first: String? = nil
    ) {
        guard let field = request.headers[.host].first?.description else { return nil }
        do throws(IETF.RFC.`3986`.URI.Host.Error) {
            let host = try IETF.RFC.`3986`.URI.Host(HTTP.Server.name(ofHost: field))
            self.init(host: host, domain: domain, first: first)
        } catch {
            return nil
        }
    }
}
