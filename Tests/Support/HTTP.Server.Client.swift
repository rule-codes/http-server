#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    @_spi(Syscall) import ISO_9945_Kernel_Test_Support
    import HTTP
    package import HTTP_Server
    import Kernel
    package import Kernel_Event
    import Thread_Event

    extension HTTP.Server {
        package final class Client: Sendable {
            package let descriptor: Int32

            package init?(port: Int, from source: (address: Swift.String, port: Int)? = nil) {
                #if canImport(Darwin)
                    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
                #else
                    let descriptor = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
                #endif
                guard descriptor >= 0 else { return nil }
                if let source {
                    var own = sockaddr_in()
                    own.sin_family = sa_family_t(AF_INET)
                    own.sin_port = in_port_t(UInt16(source.port).bigEndian)
                    own.sin_addr.s_addr = unsafe inet_addr(source.address)
                    let bound = withUnsafePointer(to: &own) { pointer in
                        unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                    }
                    guard bound == 0 else {
                        Self.close(descriptor)
                        return nil
                    }
                }
                var address = sockaddr_in()
                address.sin_family = sa_family_t(AF_INET)
                address.sin_port = in_port_t(UInt16(port).bigEndian)
                address.sin_addr.s_addr = unsafe inet_addr("127.0.0.1")
                let connected = withUnsafePointer(to: &address) { pointer in
                    unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                }
                guard connected == 0 else {
                    Self.close(descriptor)
                    return nil
                }
                self.descriptor = descriptor
            }

            package var local: Int {
                var address = sockaddr_in()
                var length = socklen_t(MemoryLayout<sockaddr_in>.size)
                let found = withUnsafeMutablePointer(to: &address) { pointer in
                    unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe getsockname(descriptor, $0, &length) }
                }
                return found == 0 ? Int(UInt16(bigEndian: address.sin_port)) : 0
            }

            package func send(_ text: String) {
                send(Array(text.utf8))
            }

            package func send(_ bytes: [UInt8]) {
                _ = bytes.withUnsafeBytes { unsafe write(descriptor, $0.baseAddress, $0.count) }
            }

            package func finish() {
                _ = shutdown(descriptor, Int32(SHUT_WR))
            }

            package func awaiting<Value>(_ interest: Kernel.Event.Interest, _ attempt: () -> Value?) async -> Value? {
                let lent = Kernel.Descriptor(_rawValue: descriptor)
                var value: Value?
                do {
                    let actor = try Kernel.Event.Actor.shared()
                    let registration = try await actor.register(lent: lent)
                    while !Task.isCancelled {
                        value = attempt()
                        if value != nil { break }
                        do { try await actor.wait(registration, for: interest) } catch { break }
                    }
                    await actor.deregister(registration, lent: lent)
                } catch {}
                _ = lent.take()
                return value
            }

            package func arrived(into buffer: inout [UInt8]) async -> Int {
                await awaiting(.read) {
                    var count = buffer.withUnsafeMutableBytes { unsafe recv(descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                    if count < 0, errno == ECONNRESET {
                        count = buffer.withUnsafeMutableBytes { unsafe recv(descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                    }
                    return count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) ? nil : count
                } ?? -1
            }

            package func read(until marker: String) async -> String {
                var received: [UInt8] = []
                var buffer = [UInt8](repeating: 0, count: 4096)
                while !String(decoding: received, as: UTF8.self).contains(marker) {
                    let count = await arrived(into: &buffer)
                    if count <= 0 { break }
                    received += buffer[..<count]
                }
                return String(decoding: received, as: UTF8.self)
            }

            package func drain() async -> Int {
                var buffer = [UInt8](repeating: 0, count: 64 * 1024)
                var received = 0
                while true {
                    let count = await arrived(into: &buffer)
                    if count <= 0 { return received }
                    received += count
                }
            }

            package func ended() async -> Bool {
                var buffer = [UInt8](repeating: 0, count: 4096)
                while true {
                    let count = await arrived(into: &buffer)
                    if count <= 0 { return count == 0 }
                }
            }

            package var isQuiet: Bool {
                var byte: UInt8 = 0
                let count = unsafe recv(descriptor, &byte, 1, Int32(MSG_DONTWAIT | MSG_PEEK))
                return count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)
            }

            package func reset() {
                var lingering = linger(l_onoff: 1, l_linger: 0)
                _ = unsafe setsockopt(descriptor, SOL_SOCKET, SO_LINGER, &lingering, socklen_t(MemoryLayout<linger>.size))
                Self.close(descriptor)
            }

            package func close() {
                _ = shutdown(descriptor, Int32(SHUT_RDWR))
                Self.close(descriptor)
            }

            package static func close(_ descriptor: Int32) {
                #if canImport(Darwin)
                    _ = Darwin.close(descriptor)
                #else
                    _ = Glibc.close(descriptor)
                #endif
            }
        }
    }
#endif
