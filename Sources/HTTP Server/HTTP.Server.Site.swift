public import Byte
public import HTTP
public import IETF_RFC_3986
public import IETF_RFC_9110

extension HTTP.Server {
    public struct Site: Sendable {
        public let assets: Assets

        public let missing: Asset?

        public let canonical: Canonical?

        public let fields: [IETF.RFC.`9110`.Field]

        public init(_ assets: Assets, missing: Asset? = nil, canonical: Canonical? = nil, fields: [IETF.RFC.`9110`.Field] = []) {
            self.assets = assets
            self.missing = missing
            self.canonical = canonical
            self.fields = fields
        }
    }
}

extension HTTP.Server.Site {
    public static let index = "index.html"

    public func answer<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
        var answer = canonical?.answer(request) ?? found(request)
        for field in fields {
            answer.headers.remove(field.name)
        }
        for field in fields {
            answer.headers.append(field)
        }
        return answer
    }

    private func found<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
        let retrieval = request.method == .get || request.method == .head
        guard let path = request.target.path else { return absent(request) }
        let slashed = path.segments.last?.isEmpty ?? false
        let directory = path.segments.isEmpty || slashed
        let parents = slashed ? [String](path.segments.dropLast()) : path.segments
        if let asset = asset(directory ? parents + [Self.index] : path.segments) {
            guard retrieval else {
                let allowed = IETF.RFC.`9110`.Field(name: .allow, value: IETF.RFC.`9110`.Field.Value(unchecked: "GET, HEAD"))
                return IETF.RFC.`9110`.Message.Response(status: .methodNotAllowed, headers: [allowed], content: [])
            }
            var answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .ok, type: asset.type, content: asset.content)
            answer.headers.append(
                IETF.RFC.`9110`.Field(name: .acceptRanges, value: IETF.RFC.`9110`.Field.Value(acceptRanges: .bytes))
            )
            if asset.lasting { answer.last() }
            return IETF.RFC.`9110`.Message.Response(delivering: answer, to: request)
        }
        guard retrieval, !directory, asset(parents + [Self.index]) != nil, let reference = request.target.reference else { return absent(request) }
        guard let mark = reference.firstIndex(of: "?") else { return IETF.RFC.`9110`.Message.Response(moved: reference + "/") }
        return IETF.RFC.`9110`.Message.Response(moved: reference[..<mark] + "/" + reference[mark...])
    }

    private func asset(_ segments: [String]) -> HTTP.Server.Asset? {
        do throws(IETF.RFC.`3986`.URI.Path.Error) {
            return assets.assets[try IETF.RFC.`3986`.URI.Path(segments: segments)]
        } catch {
            return nil
        }
    }

    private func absent<Asked>(_ request: IETF.RFC.`9110`.Message.Request<Asked>) -> IETF.RFC.`9110`.Message.Response<[Byte]> {
        guard let missing else { return IETF.RFC.`9110`.Message.Response(text: "Not found\n", status: .notFound) }
        let answer = IETF.RFC.`9110`.Message.Response<[Byte]>(status: .notFound, type: missing.type, content: missing.content)
        return IETF.RFC.`9110`.Message.Response(delivering: answer, to: request)
    }
}

extension HTTP.Server.Site: Swift.Equatable {}
extension HTTP.Server.Site: Swift.Hashable {}
