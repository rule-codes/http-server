public import Cardinal
public import HTTP_Server

extension HTTP.Server {
    public struct Crawl: Sendable {
        public let origin: String

        public let pages: [IETF.RFC.`9110`.Target: Page]

        public let sitemap: [String]

        public let robots: IETF.RFC.`9309`.File

        public let llms: String

        public init(
            origin: String,
            start: [IETF.RFC.`9110`.Target] = [IETF.RFC.`9110`.Target(unchecked: "/")],
            follows: @Sendable (_ path: IETF.RFC.`9110`.Target, _ on: Page) -> Bool = { path, _ in path.query == nil },
            limit: Cardinal = .max,
            answer: @Sendable (_ path: IETF.RFC.`9110`.Target) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
        ) async {
            self.origin = origin
            robots = IETF.RFC.`9309`.File(parsing: Page.text(of: await answer(IETF.RFC.`9110`.Target(unchecked: "/robots.txt"))))
            llms = Page.text(of: await answer(IETF.RFC.`9110`.Target(unchecked: "/llms.txt")))
            let map = Page.text(of: await answer(IETF.RFC.`9110`.Target(unchecked: "/sitemap.xml")))
            sitemap = map.split(separator: "<loc>").dropFirst().map { Page.decoded(String($0.prefix { $0 != "<" })) }
            var pages: [IETF.RFC.`9110`.Target: Page] = [:]
            var queue = start + sitemap.map { Self.path($0, origin: origin) }
            while !queue.isEmpty, pages.count < Int(clamping: limit) {
                let path = queue.removeFirst()
                guard pages[path] == nil else { continue }
                let page = Page(path: path, origin: origin, response: await answer(path))
                pages[path] = page
                queue += page.links.map(\.path).filter { pages[$0] == nil && Self.isLocal($0) && follows($0, page) }
                queue += page.data.filter { pages[$0] == nil }
            }
            self.pages = pages
        }
    }
}

extension HTTP.Server.Crawl {
    public static func path(_ address: String, origin: String) -> IETF.RFC.`9110`.Target {
        let rest = address.hasPrefix(origin) ? String(address.dropFirst(origin.count)) : address
        return IETF.RFC.`9110`.Target(unchecked: rest.isEmpty ? "/" : rest)
    }

    public func address(_ path: IETF.RFC.`9110`.Target) -> String {
        let text = path.text
        return origin + (text == "/" ? "" : text)
    }

    static func isLocal(_ path: IETF.RFC.`9110`.Target) -> Bool {
        let text = path.text
        return text.hasPrefix("/") && !text.hasPrefix("//")
    }

    public var indexed: [Page] { pages.values.filter(\.indexed).sorted { $0.path.text < $1.path.text } }

    public func open(_ path: IETF.RFC.`9110`.Target) -> Bool {
        let crawler: IETF.RFC.`9309`.User.Agent
        let target: IETF.RFC.`9309`.Path
        do throws(IETF.RFC.`9309`.User.Agent.Error) {
            crawler = try IETF.RFC.`9309`.User.Agent("*")
        } catch {
            return false
        }
        do throws(IETF.RFC.`9309`.Path.Error) {
            target = try IETF.RFC.`9309`.Path(path.text)
        } catch {
            return false
        }
        return robots.allows(target, for: crawler)
    }

    public func violations() -> [HTTP.Server.Crawl.Violation] {
        var found: [HTTP.Server.Crawl.Violation] = []
        let listed = Set(sitemap)
        for address in sitemap {
            let path = Self.path(address, origin: origin)
            if pages[path]?.status != .ok {
                found.append(HTTP.Server.Crawl.Violation(path: path, law: .reached, detail: "answers \(pages[path]?.status.code ?? 0)"))
            }
        }
        for page in pages.values.sorted(by: { $0.path.text < $1.path.text }) {
            let path = page.path
            let address = address(path)
            if page.isPage, page.status == .ok, page.indexed != listed.contains(address) {
                found.append(HTTP.Server.Crawl.Violation(path: path, law: .listed, detail: page.indexed ? "indexed, not in the sitemap" : "in the sitemap, not indexed"))
            }
            if page.isData, page.response.isIndexed {
                found.append(HTTP.Server.Crawl.Violation(path: path, law: .copies, detail: "no X-Robots-Tag: noindex"))
            }
            for link in page.links where Self.isLocal(link.path) && link.rel?.contains("nofollow") != true {
                guard let target = pages[link.path] else { continue }
                if target.status != .ok {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .links, detail: "\(link.path.text) answers \(target.status.code)"))
                }
            }
            guard page.isPage, page.status == .ok else { continue }
            if page.indexed {
                if page.canonicals != [address] {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .canonical, detail: "\(page.canonicals)"))
                }
                let count = page.description?.count ?? 0
                if !(70...160).contains(count) {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .description, detail: "\(count) characters"))
                }
                if page.headings != 1 {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .heading, detail: "\(page.headings) h1 elements"))
                }
                if !open(path) {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .open, detail: "disallowed"))
                }
                for alternate in page.alternates {
                    guard alternate.language != "x-default" else { continue }
                    let other = pages[Self.path(alternate.address, origin: origin)]
                    if other?.alternates.contains(where: { $0.address == address }) != true {
                        found.append(HTTP.Server.Crawl.Violation(path: path, law: .languages, detail: "\(alternate.address) does not list it back"))
                    }
                }
                if !page.alternates.isEmpty, !page.alternates.contains(where: { $0.address == address }) {
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .languages, detail: "does not list itself"))
                }
            } else if !page.canonicals.isEmpty {
                found.append(HTTP.Server.Crawl.Violation(path: path, law: .canonical, detail: "an unindexed page names \(page.canonicals)"))
            }
        }
        return found
    }
}

extension IETF.RFC.`9110`.Target {
    var text: String { reference ?? "" }
}

extension HTTP.Server.Crawl: Swift.Equatable {}
extension HTTP.Server.Crawl: Swift.Hashable {}
