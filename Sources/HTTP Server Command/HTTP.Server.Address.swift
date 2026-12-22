#if Command
    public import Command
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_3986
    public import IETF_RFC_791

    extension HTTP.Server {
        public struct Address: Sendable, Hashable {
            public var bind: IETF.RFC.`3986`.URI.Host
            public var port: IETF.RFC.`3986`.URI.Port

            public init(bind: IETF.RFC.`3986`.URI.Host = .ipv4(.loopback), port: IETF.RFC.`3986`.URI.Port = 8080) {
                self.bind = bind
                self.port = port
            }
        }
    }

    extension HTTP.Server.Address {
        public static var schema: Command::Command.Schema.Definition<Self> {
            .init {
                Command::Command.Option(
                    \.bind,
                    name: .long(.literal("bind")),
                    placeholder: "address",
                    help: .init(abstract: "The address to listen on (default: 127.0.0.1).")
                ) { text throws(Command::Command.Error) in
                    do throws(IETF.RFC.`3986`.URI.Host.Error) { return try .init(text) } catch { throw .validationFailed(reason: "\(text) is not a host") }
                }
                Command::Command.Option(
                    \.port,
                    name: .long(.literal("port")),
                    placeholder: "port",
                    help: .init(abstract: "The port to listen on (default: PORT, else 8080)."),
                    environment: "PORT"
                ) { text throws(Command::Command.Error) in
                    guard let port = Swift.UInt16(text) else { throw .validationFailed(reason: "\(text) is not a port") }
                    return .init(port)
                }
            }
        }

        public func refusal(of command: String, reason: String) -> String {
            "\(command) could not run on \(HTTP.Server.name(of: bind)) port \(port.value): \(reason). If another server holds that port, stop it or pass --port <port>."
        }
    }
#endif
