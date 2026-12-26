#if Socket && !os(Windows)
    import Byte
    import HTTP
    import HTTP_Server
    import IETF_RFC_7541
    import IETF_RFC_9110
    import IETF_RFC_9113

    extension HTTP.Server.Responder.Multiplex.Parcel {
        init?(
            _ answer: IETF.RFC.`9110`.Message.Response<[Byte]>,
            _ delivery: HTTP.Server.Responder.Delivery
        ) {
            let codings = HTTP.Server.Responder.tokens(answer.headers[.transferEncoding])
            guard codings.allSatisfy({ $0.isEmpty || $0 == "chunked" }) else { return nil }
            let content = answer.content ?? []
            var headers = answer.headers
            if answer.status.code != 304, headers[.contentLength].isEmpty {
                headers.append(
                    IETF.RFC.`9110`.Field(
                        name: .contentLength,
                        value: IETF.RFC.`9110`.Field.Value(unchecked: "\(content.count)")
                    )
                )
            }
            guard
                let opening = HTTP.Server.Responder.Opening(headers, answer.status),
                !delivery.content || opening.stated == content.count,
                let head = Self.head(answer.status, opening.headers, delivery),
                let trailers = Self.trailers(answer.trailers)
            else { return nil }
            self.init(
                head: head,
                content: delivery.content ? content : [],
                trailers: delivery.content ? trailers : []
            )
        }

        static func head(
            _ status: IETF.RFC.`9110`.Status,
            _ headers: IETF.RFC.`9110`.Message.Headers,
            _ delivery: HTTP.Server.Responder.Delivery
        ) -> [IETF.RFC.`7541`.Field]? {
            guard !status.isInformational else { return nil }
            var headers = headers.forwarded()
            if !delivery.coded { headers.remove(.contentLength) }
            do throws(IETF.RFC.`9113`.Error) {
                let response = IETF.RFC.`9110`.Message.Response<[Byte]>(status: status, headers: headers)
                return try IETF.RFC.`9113`.Field.Section(response).fields.map { IETF.RFC.`7541`.Field($0) }
            } catch {
                return nil
            }
        }

        static func trailers(_ trailers: IETF.RFC.`9110`.Message.Trailers) -> [IETF.RFC.`7541`.Field]? {
            let kept = IETF.RFC.`9110`.Message.Headers(Array(trailers)).forwarded()
            do throws(IETF.RFC.`9113`.Error) {
                return try IETF.RFC.`9113`.Field.Section(IETF.RFC.`9110`.Message.Trailers(Array(kept)))
                    .fields.map { IETF.RFC.`7541`.Field($0) }
            } catch {
                return nil
            }
        }
    }
#endif
