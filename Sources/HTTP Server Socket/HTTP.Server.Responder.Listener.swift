#if Socket && !os(Windows)
    import Async_Shutdown
    import Cardinal
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_3986
    import Ownership
    public import Socket

    extension HTTP.Server.Responder {
        public final class Listener: Sendable {
            public let address: Socket.Address

            let host: IETF.RFC.`3986`.URI.Host

            let responder: HTTP.Server.Responder

            let listener: Ownership.Latch<Socket.Listener>

            init(
                _ listener: consuming Socket.Listener,
                at address: Socket.Address,
                of host: IETF.RFC.`3986`.URI.Host,
                for responder: HTTP.Server.Responder
            ) {
                self.address = address
                self.host = host
                self.responder = responder
                self.listener = Ownership.Latch(listener)
            }
        }
    }

    extension HTTP.Server.Responder.Listener {
        public var port: IETF.RFC.`3986`.URI.Port {
            switch address {
            case .ipv4(let address): IETF.RFC.`3986`.URI.Port(UInt16(bigEndian: address.port.bigEndian))
            case .ipv6(let address): IETF.RFC.`3986`.URI.Port(UInt16(bigEndian: address.port.bigEndian))
            case .unix: 0
            }
        }

        public func run(within grace: Duration? = HTTP.Server.Responder.deadline) async {
            guard let listener = listener.take() else { return }
            let latch = Ownership.Latch(listener)
            let exchanges = HTTP.Server.Responder.Exchanges(on: responder.clock)
            responder.log(.started(host: HTTP.Server.name(of: host), port: Int(port.value)))
            await Async.Shutdown.handling {
                await withTaskCancellationHandler {
                    await Async.Shutdown.cancelling { [self] in
                        if let listener = latch.take() { await accept(from: listener, into: exchanges) }
                    }
                    await exchanges.ended()
                } onCancel: {
                    exchanges.stop(within: grace)
                }
            } onRequest: {
                exchanges.drain(within: grace)
            }
            responder.log(.stopped)
        }

        public func close() async {
            if let listener = listener.take() { await listener.close() }
        }

        private func accept(from listener: consuming Socket.Listener, into exchanges: HTTP.Server.Responder.Exchanges) async {
            while !Task.isCancelled {
                await exchanges.room(below: max(1, Int(bitPattern: responder.limits.connections)))
                guard !Task.isCancelled else { break }
                let accepted: Socket.Accepted
                do throws(Socket.Failure) {
                    accepted = try await listener.accept()
                } catch {
                    guard !Task.isCancelled else { break }
                    do { try await ContinuousClock().sleep(for: .milliseconds(10)) } catch { break }
                    continue
                }
                let below = HTTP.Server.Responder.Below(accepted.connection, peer: accepted.peer)
                responder.start(accepted.connection, below, in: exchanges)
            }
            await listener.close()
        }
    }
#endif
