#if Command
    import Command
    import HTTP
    import HTTP_Server
    import HTTP_Server_Command
    import IETF_RFC_3986
    import IETF_RFC_791
    import Testing

    struct Serve: Command::Command.`Protocol` {
        var address = HTTP.Server.Address()

        static var configuration: Command::Command.Configuration { .init(name: "serve") }

        static var schema: Command::Command.Schema.Definition<Self> {
            .init { Command::Command.Group(\.address, schema: HTTP.Server.Address.schema) }
        }

        mutating func run() async throws(Command::Command.Error) {}
    }

    @Suite
    struct `HTTP Server Command Tests` {
        static func address(_ arguments: [String]) throws -> HTTP.Server.Address {
            try Command::Command.parse(Serve.self, from: arguments, initial: Serve()).address
        }

        @Test
        func `a server listens on the loopback address and port 8080 unless it is told otherwise`() {
            #expect(HTTP.Server.Address() == HTTP.Server.Address(bind: .ipv4(.loopback), port: 8080))
        }

        @Test
        func `the options name the address and the port`() throws {
            let address = try Self.address(["--bind", "0.0.0.0", "--port", "80"])
            #expect(address == HTTP.Server.Address(bind: try .init("0.0.0.0"), port: 80))
        }

        @Test(arguments: [["--port", "eighty"], ["--port", "65536"], ["--bind", "a b"]])
        func `a port or a host that cannot be read is refused`(arguments: [String]) {
            #expect(throws: (any Swift.Error).self) { try Self.address(arguments) }
        }

        @Test
        func `a taken port is named with what to do about it`() {
            #expect(
                HTTP.Server.Address().refusal(of: "serve", reason: "address in use")
                    == "serve could not run on 127.0.0.1 port 8080: address in use. If another server holds that port, stop it or pass --port <port>."
            )
        }

        @Test(arguments: [("[2001:db8::1]", "2001:db8::1"), ("[v1.a]", "[v1.a]"), ("rule.codes", "rule.codes")])
        func `each form of host is named in the refusal`(host: String, name: String) throws {
            let address = HTTP.Server.Address(bind: try .init(host), port: 80)
            #expect(address.refusal(of: "serve", reason: "taken").hasPrefix("serve could not run on \(name) port 80: taken."))
        }
    }
#endif
