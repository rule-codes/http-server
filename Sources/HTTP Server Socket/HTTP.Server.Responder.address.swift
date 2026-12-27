#if Socket && !os(Windows)
    import HTTP
    public import HTTP_Server
    public import IETF_RFC_3986
    import IETF_RFC_768
    import IO
    import IP_Address
    import Kernel
    import Kernel_Signal
    import Socket
    import Socket_Event
    import Socket_IP_Address

    extension HTTP.Server.Responder {
        public func serve(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) async throws(Error) {
            let signals: Kernel.Signal.Stream
            do throws(Kernel.Signal.Stream.Error) {
                signals = try Kernel.Signal.Stream(Kernel.Signal.Termination.signals)
            } catch {
                throw .failed("\(error)")
            }
            defer { withExtendedLifetime(signals) {} }
            let ended = await withTaskGroup(of: Result<Void, HTTP.Server.Responder.Error>.self) { group in
                group.addImmediateTask { .success(await Self.first(of: signals)) }
                group.addTask {
                    do throws(HTTP.Server.Responder.Error) {
                        return .success(await (try bind(host: host, port: port)).run(within: deadline))
                    } catch {
                        return .failure(error)
                    }
                }
                var ended: Result<Void, HTTP.Server.Responder.Error> = .success(())
                for await each in group {
                    group.cancelAll()
                    if case .failure = each { ended = each }
                }
                return ended
            }
            if case .failure(let error) = ended { throw error }
        }

        public func bind(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) async throws(Error) -> Listener {
            if case .ipvFuture(let literal) = host {
                throw .unsupportedAddressMechanism(versionFlag: literal.versionFlag)
            }
            guard let address = Self.address(host: host, port: port) else {
                throw .unbound(host: HTTP.Server.name(of: host), port: Int(port.value), reason: "\(HTTP.Server.name(of: host)) is not an IP address")
            }
            let io: IO<Socket.Capabilities>
            do throws(Socket.Failure) {
                io = try .platform()
            } catch {
                throw .failed("\(error)")
            }
            let listener: Socket.Listener
            do throws(Socket.Failure) {
                listener = try await Socket.Listener(on: address, io: io)
            } catch {
                throw .unbound(host: HTTP.Server.name(of: host), port: Int(port.value), reason: "\(error)")
            }
            let bound = Self.address(of: listener) ?? address
            return Listener(listener, at: bound, of: host, for: self)
        }

        public func serve(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port, beside work: [@Sendable () async -> Void]) async throws(Error) {
            let ended = await withTaskGroup(of: Void.self) { group -> Result<Void, HTTP.Server.Responder.Error> in
                for each in work { group.addTask { await each() } }
                let ended: Result<Void, HTTP.Server.Responder.Error>
                do throws(HTTP.Server.Responder.Error) {
                    try await serve(host: host, port: port)
                    ended = .success(())
                } catch {
                    ended = .failure(error)
                }
                group.cancelAll()
                return ended
            }
            if case .failure(let error) = ended { throw error }
        }
    }

    extension HTTP.Server.Responder {
        static func address(host parsed: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) -> Socket.Address? {
            if let address = parsed.ipv4Address { return Socket.Address(.v4(address), port: IETF.RFC.`768`.Port(port.value)) }
            if let address = parsed.ipv6Address { return Socket.Address(.v6(address), port: IETF.RFC.`768`.Port(port.value)) }
            return nil
        }

        static func address(of listener: borrowing Socket.Listener) -> Socket.Address? {
            do throws(Socket.Failure) { return try listener.address } catch { return nil }
        }
    }
#endif
