#if Folder && Socket && !os(Windows)
    import HTTP_Server_Socket_Test_Support
    import Byte
    import File_System
    import File_System_Test_Support
    import HTTP
    import HTTP_Server
    import HTTP_Server_Folder
    import HTTP_Server_Socket
    import IETF_RFC_3986
    import IETF_RFC_9110
    import Testing

    #if os(Linux)
        import Glibc
    #endif

    @Suite struct `Folder Tests` {
        static let page = "<!doctype html>" + String(repeating: "<p>words</p>", count: 200)

        static func site() throws -> HTTP.Server.Site {
            let assets = try File.Directory.temporary { directory in
                let root = String(directory.path)
                try File.System.Create.Directory.create(at: File.Path(root + "/about"))
                for (name, text) in [
                    ("index.html", page), ("about/index.html", "about us"), ("style.css", "body{}"),
                    ("film.mp4", "0123456789"), ("404.html", "nothing here"), (".env", "secret"),
                ] {
                    try File(File.Path(root + "/" + name)).write.atomic(text)
                }
                return try HTTP.Server.Assets(folder: directory.path)
            }
            return HTTP.Server.Site(
                assets,
                missing: assets.assets[try IETF.RFC.`3986`.URI.Path("/404.html")],
                canonical: HTTP.Server.Canonical(only: try IETF.RFC.`3986`.URI("https://rule.codes")),
                fields: [IETF.RFC.`9110`.Field(name: .init(unchecked: "X-Stated"), value: .init(unchecked: "yes"))]
            )
        }

        static func asked(_ line: String, _ fields: String = "", host: String = "rule.codes") async throws -> String {
            let site = try site()
            let events = HTTP.Server.Event.Log()
            let responder = HTTP.Server.Responder(limit: { _ in 64 }, log: events.log, answer: { request in site.answer(request) })
            let server = Task { try await responder.serve(host: try IETF.RFC.`3986`.URI.Host("127.0.0.1"), port: .init(0)) }
            defer { server.cancel() }
            let port = try await events.port()
            let socket = try #require(HTTP.Server.Client(port: port))
            socket.send("\(line) HTTP/1.1\r\nHost: \(host)\r\n\(fields)Connection: close\r\n\r\n")
            let answer = await socket.read(until: "\u{0}")
            socket.close()
            return answer
        }

        @Test(arguments: [
            ("/", "text/html; charset=utf-8"), ("/style.css", "text/css; charset=utf-8"), ("/film.mp4", "video/mp4"),
        ])
        func `a file of the folder is served with its content type and the stated headers`(path: String, type: String) async throws {
            let answer = try await Self.asked("GET \(path)")
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.contains("Content-Type: \(type)\r\n"), "\(answer)")
            #expect(answer.contains("X-Stated: yes\r\n"))
        }

        @Test
        func `HEAD answers with the length of the file and no body`() async throws {
            let answer = try await Self.asked("HEAD /film.mp4")
            #expect(answer.hasPrefix("HTTP/1.1 200"))
            #expect(answer.contains("Content-Length: 10\r\n"))
            #expect(answer.hasSuffix("\r\n\r\n"))
        }

        @Test(arguments: [("bytes=2-4", "bytes 2-4/10", "234"), ("bytes=7-", "bytes 7-9/10", "789"), ("bytes=-2", "bytes 8-9/10", "89")])
        func `a byte range is answered with that part of the file`(range: String, content: String, body: String) async throws {
            let answer = try await Self.asked("GET /film.mp4", "Range: \(range)\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 206"))
            #expect(answer.contains("Content-Range: \(content)\r\n"))
            #expect(answer.hasSuffix("\r\n\r\n\(body)"))
        }

        @Test
        func `a range past the end is refused with the length, and a range held against another tag is answered whole`() async throws {
            let past = try await Self.asked("GET /film.mp4", "Range: bytes=20-\r\n")
            #expect(past.hasPrefix("HTTP/1.1 416"))
            #expect(past.contains("Content-Range: bytes */10\r\n"))
            let stale = try await Self.asked("GET /film.mp4", "Range: bytes=2-4\r\nIf-Range: \"other\"\r\n")
            #expect(stale.hasPrefix("HTTP/1.1 200"))
            #expect(stale.hasSuffix("0123456789"))
        }

        @Test
        func `a page is compressed for a reader that takes gzip`() async throws {
            let answer = try await Self.asked("HEAD /", "Accept-Encoding: gzip\r\n")
            #expect(answer.contains("Content-Encoding: gzip\r\n"))
            let site = try Self.site()
            var request = IETF.RFC.`9110`.Message.Request<[Byte]>(method: .get, target: .init(unchecked: "/"), headers: [], content: nil)
            request.headers.append(IETF.RFC.`9110`.Field(name: .acceptEncoding, value: .init(unchecked: "gzip")))
            let sent = try #require(site.answer(request).content)
            #expect(sent.count < Self.page.utf8.count)
            #expect(sent.prefix(2).map(\.bitPattern) == [0x1F, 0x8B])
        }

        @Test(arguments: [("www.rule.codes", ""), ("other.example", ""), ("rule.codes", "X-Forwarded-Proto: http\r\n")])
        func `another host name or plain http moves to the one origin with 308`(host: String, fields: String) async throws {
            let answer = try await Self.asked("GET /about/?a=1", fields, host: host)
            #expect(answer.hasPrefix("HTTP/1.1 308"))
            #expect(answer.contains("Location: https://rule.codes/about/?a=1\r\n"))
            #expect(answer.contains("X-Stated: yes\r\n"))
        }

        @Test
        func `a folder asked without its slash moves to it`() async throws {
            let answer = try await Self.asked("GET /about?a=1", "X-Forwarded-Proto: https\r\n")
            #expect(answer.hasPrefix("HTTP/1.1 308"))
            #expect(answer.contains("Location: /about/?a=1\r\n"))
        }

        @Test(arguments: ["/nothing", "/.env", "/about/nothing"])
        func `an unknown path or a hidden file answers 404 with the stated page`(path: String) async throws {
            let answer = try await Self.asked("GET \(path)")
            #expect(answer.hasPrefix("HTTP/1.1 404"))
            #expect(answer.contains("X-Stated: yes\r\n"))
            #expect(answer.hasSuffix("nothing here"))
        }

        @Test
        func `a folder that is not there is a failure to list it`() throws {
            let path: File.Path = "/nowhere/at/all"
            #expect(throws: HTTP.Server.Assets.Failure.list(.pathNotFound(path))) { try HTTP.Server.Assets(folder: path) }
        }

        @Test
        func `a link in the folder is not served, and a name is written as a path`() throws {
            let paths = try File.Directory.temporary { directory in
                let root = String(directory.path)
                try File(File.Path(root + "/a b.txt")).write.atomic("words")
                try File.System.Create.Directory.create(at: File.Path(root + "/.well-known"))
                try File(File.Path(root + "/.well-known/security.txt")).write.atomic("words")
                try File.System.Link.Symbolic.create(at: File.Path(root + "/link.txt"), pointingTo: File.Path(root + "/a b.txt"))
                return try HTTP.Server.Assets(folder: directory.path).assets.keys.map(\.description).sorted()
            }
            #expect(paths == ["/.well-known/security.txt", "/a%20b.txt"])
        }

        #if os(Linux)
            @Test
            func `a file that cannot be read is a failure to read it`() throws {
                let path: File.Path = "/proc/sys/vm"
                let failure = #expect(throws: HTTP.Server.Assets.Failure.self) { try HTTP.Server.Assets(folder: path) }
                guard case .read = failure else {
                    Issue.record("\(String(describing: failure))")
                    return
                }
            }

            @Test
            func `a file whose name is not UTF-8 is not served`() throws {
                let paths = try File.Directory.temporary { directory in
                    let root = String(directory.path)
                    try File(File.Path(root + "/a.txt")).write.atomic("words")
                    let name = Array(root.utf8CString.dropLast()) + [CChar(bitPattern: 0x2F), CChar(bitPattern: 0xFF), 0]
                    let descriptor = unsafe creat(name, 0o600)
                    try #require(descriptor >= 0)
                    HTTP.Server.Client.close(descriptor)
                    return try HTTP.Server.Assets(folder: directory.path).assets.keys.map(\.description)
                }
                #expect(paths == ["/a.txt"])
            }
        #endif
    }
#endif
