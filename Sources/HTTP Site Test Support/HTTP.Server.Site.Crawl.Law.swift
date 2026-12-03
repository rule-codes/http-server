public import HTTP
public import HTTP_Server
public import HTTP_Site
import RFC_9110

extension HTTP.Server.Site.Crawl {
    /// One way a crawled site breaks a law every site keeps.
    public struct Violation: Sendable, Hashable, CustomStringConvertible {
        public let path: String

        public let law: Law

        public let detail: String

        public init(path: String, law: Law, detail: String) {
            self.path = path
            self.law = law
            self.detail = detail
        }

        public var description: String { "\(path): \(law.rawValue): \(detail)" }
    }

    /// The laws a crawl checks on every site.
    public enum Law: String, Sendable, Hashable, CaseIterable {
        case listed = "a page is indexed exactly when the sitemap lists it"
        case canonical = "an indexed page names itself as its canonical, once and in full; another page names none"
        case languages = "an indexed page lists each language version, and each lists it back"
        case description = "an indexed page describes itself in 70 to 160 characters"
        case heading = "an indexed page has one h1"
        case open = "robots.txt opens every indexed page"
        case links = "every link inside the site answers 200 without a redirect"
        case copies = "every JSON copy is noindex"
        case reached = "every address the sitemap lists answers 200"
    }

    /// Every break of every law, in the order of the paths.
    public func violations() -> [Violation] {
        var found: [Violation] = []
        let listed = Set(sitemap)
        for address in sitemap {
            let path = Self.path(address, origin: origin)
            if pages[path]?.status != .ok {
                found.append(Violation(path: path, law: .reached, detail: "answers \(pages[path]?.status.code ?? 0)"))
            }
        }
        for page in pages.values.sorted(by: { $0.path < $1.path }) {
            let path = page.path
            let address = address(path)
            if page.isPage, page.status == .ok, page.indexed != listed.contains(address) {
                found.append(Violation(path: path, law: .listed, detail: page.indexed ? "indexed, not in the sitemap" : "in the sitemap, not indexed"))
            }
            if page.isData, page.response.isIndexed {
                found.append(Violation(path: path, law: .copies, detail: "no X-Robots-Tag: noindex"))
            }
            for link in page.links where Self.isLocal(link.path) && link.rel?.contains("nofollow") != true {
                guard let target = pages[link.path] else { continue }
                if target.status != .ok {
                    found.append(Violation(path: path, law: .links, detail: "\(link.path) answers \(target.status.code)"))
                }
            }
            guard page.isPage, page.status == .ok else { continue }
            if page.indexed {
                if page.canonicals != [address] {
                    found.append(Violation(path: path, law: .canonical, detail: "\(page.canonicals)"))
                }
                let count = page.description?.count ?? 0
                if !(70...160).contains(count) {
                    found.append(Violation(path: path, law: .description, detail: "\(count) characters"))
                }
                if page.headings != 1 {
                    found.append(Violation(path: path, law: .heading, detail: "\(page.headings) h1 elements"))
                }
                if !open(path) {
                    found.append(Violation(path: path, law: .open, detail: "disallowed"))
                }
                for alternate in page.alternates {
                    guard alternate.language != "x-default" else { continue }
                    let other = pages[Self.path(alternate.address, origin: origin)]
                    if other?.alternates.contains(where: { $0.address == address }) != true {
                        found.append(Violation(path: path, law: .languages, detail: "\(alternate.address) does not list it back"))
                    }
                }
                if !page.alternates.isEmpty, !page.alternates.contains(where: { $0.address == address }) {
                    found.append(Violation(path: path, law: .languages, detail: "does not list itself"))
                }
            } else if !page.canonicals.isEmpty {
                found.append(Violation(path: path, law: .canonical, detail: "an unindexed page names \(page.canonicals)"))
            }
        }
        return found
    }
}
