public import Byte
public import HTTP
public import HTTP_Server
public import HTTP_Site
public import IETF_RFC_9309
public import RFC_9110

extension HTTP.Server.Site {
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

        /// A path on the site for an address, given with or without the origin.
        public static func path(_ address: String, origin: String) -> String {
            let rest = address.hasPrefix(origin) ? String(address.dropFirst(origin.count)) : address
            return rest.isEmpty ? "/" : rest
        }

        /// The full address of a path on the site; the home page is the bare origin.
        public func address(_ path: String) -> String {
            origin + (path == "/" ? "" : path)
        }

        static func isLocal(_ path: String) -> Bool {
            path.hasPrefix("/") && !path.hasPrefix("//")
        }

        /// The pages a search engine may list, by path.
        public var indexed: [Page] { pages.values.filter(\.indexed).sorted { $0.path < $1.path } }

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
    }
}
