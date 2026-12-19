#if Socket && !os(Windows)
    import HTTP
    public import HTTP_Server
    public import IETF_RFC_3986
    import IETF_RFC_768
    import IO
    import IP_Address
    import Ownership
    import Socket
    import Socket_Event
    import Socket_IP_Address

    extension HTTP.Server.Responder {
        public func serve(host: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) async throws(Error) {
            guard let address = Self.address(host: host, port: port) else {
                throw .unbound(host: "\(host)", port: Int(port.value), reason: "\(host) is not an IP address")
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
                throw .unbound(host: "\(host)", port: Int(port.value), reason: "\(error)")
            }
            log(.started(host: "\(host)", port: Self.port(of: listener) ?? Int(port.value)))
            let exchanges = Exchanges()
            while !Task.isCancelled {
                let accepted: Socket.Accepted
                do throws(Socket.Failure) {
                    accepted = try await listener.accept()
                } catch {
                    guard !Task.isCancelled else { break }
                    // swift-linter:disable:next do throws for typed catch
                    // REASON: Clock.sleep throws untyped; a refused accept, such as when no descriptor is free, waits a moment before the next
                    do { try await ContinuousClock().sleep(for: .milliseconds(10)) } catch { break }
                    continue
                }
                let connection = Ownership.Latch(accepted.connection)
                exchanges.start { [self] id in
                    guard let connection = connection.take() else { return }
                    await converse(connection, id, exchanges)
                }
            }
            await listener.close()
            await exchanges.stop()
            log(.stopped)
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
            try ended.get()
        }
    }

    extension HTTP.Server.Responder {
        static func address(host parsed: IETF.RFC.`3986`.URI.Host, port: IETF.RFC.`3986`.URI.Port) -> Socket.Address? {
            if let address = parsed.ipv4Address { return Socket.Address(.v4(address), port: IETF.RFC.`768`.Port(port.value)) }
            if let address = parsed.ipv6Address { return Socket.Address(.v6(address), port: IETF.RFC.`768`.Port(port.value)) }
            return nil
        }

        static func port(of listener: borrowing Socket.Listener) -> Int? {
            let address: Socket.Address?
            do throws(Socket.Failure) {
                address = try listener.address
            } catch {
                return nil
            }
            switch address {
            case .ipv4(let address): return Int("\(address.port)")
            case .ipv6(let address): return Int("\(address.port)")
            case .unix, nil: return nil
            }
        }
    }
#endif
