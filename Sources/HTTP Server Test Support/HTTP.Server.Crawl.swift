public import Byte
public import HTTP
public import HTTP_Server
public import IETF_RFC_9309
public import RFC_9110

extension HTTP.Server {
    /// Every page a crawler reaches on a site from its start paths, its sitemap and its links, as a search engine
    /// would see them. The site is asked in process, path by path.
    public struct Crawl: Sendable {
        /// The site's origin, without a trailing slash, as its pages write their own addresses.
        public let origin: String

        public let pages: [String: Page]

        /// The addresses the sitemap lists, in its order.
        public let sitemap: [String]

        public let robots: IETF.RFC.`9309`.File

        /// Crawls the site. `follows` says which linked path, found on which page, is fetched too; by default every
        /// path on the site without a query.
        public init(
            origin: String,
            start: [String] = ["/"],
            follows: @Sendable (_ path: String, _ on: Page) -> Bool = { path, _ in !path.contains("?") },
            answer: @Sendable (_ path: String) async -> IETF.RFC.`9110`.Message.Response<[Byte]>
        ) async {
            self.origin = origin
            robots = IETF.RFC.`9309`.File(parsing: Page.text(of: await answer("/robots.txt")))
            let map = Page.text(of: await answer("/sitemap.xml"))
            sitemap = map.split(separator: "<loc>").dropFirst().map { Page.decoded(String($0.prefix { $0 != "<" })) }
            var pages: [String: Page] = [:]
            var queue = start + sitemap.map { Self.path($0, origin: origin) }
            while !queue.isEmpty {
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
    /// A path on the site for an address, given with or without the origin.
    public static func path(_ address: String, origin: String) -> String {
        let rest = address.hasPrefix(origin) ? String(address.dropFirst(origin.count)) : address
        return rest.isEmpty ? "/" : rest
    }

    // swift-linter:disable:next raw concept
    // REASON: a URL's path on the site, written with / and not a file path
    /// The full address of a path on the site; the home page is the bare origin.
    public func address(_ path: String) -> String {
        origin + (path == "/" ? "" : path)
    }

    static func isLocal(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.hasPrefix("//")
    }

    /// The pages a search engine may list, by path.
    public var indexed: [Page] { pages.values.filter(\.indexed).sorted { $0.path < $1.path } }

    // swift-linter:disable:next raw concept
    // REASON: a URL's path on the site, written with / and not a file path
    /// True when robots.txt lets every crawler fetch the path.
    public func open(_ path: String) -> Bool {
        let crawler: IETF.RFC.`9309`.User.Agent
        let target: IETF.RFC.`9309`.Path
        do throws(IETF.RFC.`9309`.User.Agent.Error) {
            crawler = try IETF.RFC.`9309`.User.Agent("*")
        } catch {
            return false
        }
        do throws(IETF.RFC.`9309`.Path.Error) {
            target = try IETF.RFC.`9309`.Path(path)
        } catch {
            return false
        }
        return robots.allows(target, for: crawler)
    }

    /// Every break of every law, in the order of the paths.
    public func violations() -> [HTTP.Server.Crawl.Violation] {
        var found: [HTTP.Server.Crawl.Violation] = []
        let listed = Set(sitemap)
        for address in sitemap {
            let path = Self.path(address, origin: origin)
            if pages[path]?.status != .ok {
                found.append(HTTP.Server.Crawl.Violation(path: path, law: .reached, detail: "answers \(pages[path]?.status.code ?? 0)"))
            }
        }
        for page in pages.values.sorted(by: { $0.path < $1.path }) {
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
                    found.append(HTTP.Server.Crawl.Violation(path: path, law: .links, detail: "\(link.path) answers \(target.status.code)"))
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
