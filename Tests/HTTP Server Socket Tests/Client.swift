#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif

    final class Client: Sendable {
        let descriptor: Int32

        init?(port: Int, from source: (address: Swift.String, port: Int)? = nil) {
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
                    closing(descriptor)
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
                closing(descriptor)
                return nil
            }
            self.descriptor = descriptor
        }

        var local: Int {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let found = withUnsafeMutablePointer(to: &address) { pointer in
                unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe getsockname(descriptor, $0, &length) }
            }
            return found == 0 ? Int(UInt16(bigEndian: address.sin_port)) : 0
        }

        func send(_ text: String) {
            send(Array(text.utf8))
        }

        func send(_ bytes: [UInt8]) {
            _ = bytes.withUnsafeBytes { unsafe write(descriptor, $0.baseAddress, $0.count) }
        }

        func finish() {
            _ = shutdown(descriptor, Int32(SHUT_WR))
        }

        func read(until marker: String) async -> String {
            var received: [UInt8] = []
            var buffer = [UInt8](repeating: 0, count: 4096)
            while !String(decoding: received, as: UTF8.self).contains(marker) {
                let count = buffer.withUnsafeMutableBytes { unsafe recv(descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                if count > 0 {
                    received += buffer[..<count]
                } else if count == 0 {
                    break
                } else {
                    do {
                        try await Task.sleep(for: .milliseconds(10))
                    } catch {
                        break
                    }
                }
            }
            return String(decoding: received, as: UTF8.self)
        }

        func drain() async -> Int {
            var buffer = [UInt8](repeating: 0, count: 64 * 1024)
            var received = 0
            while true {
                let count = buffer.withUnsafeMutableBytes { unsafe recv(descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                if count > 0 {
                    received += count
                } else if count == 0 {
                    return received
                } else {
                    do {
                        try await Task.sleep(for: .milliseconds(10))
                    } catch {
                        return received
                    }
                }
            }
        }

        func ended(within window: Duration) async -> Bool {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let clock = ContinuousClock()
            let started = clock.now
            while clock.now - started < window {
                let count = buffer.withUnsafeMutableBytes { unsafe recv(descriptor, $0.baseAddress, $0.count, Int32(MSG_DONTWAIT)) }
                if count == 0 { return true }
                do {
                    try await Task.sleep(for: .milliseconds(10))
                } catch {
                    return false
                }
            }
            return false
        }

        func reset() {
            var lingering = linger(l_onoff: 1, l_linger: 0)
            _ = unsafe setsockopt(descriptor, SOL_SOCKET, SO_LINGER, &lingering, socklen_t(MemoryLayout<linger>.size))
            closing(descriptor)
        }

        func close() {
            _ = shutdown(descriptor, Int32(SHUT_RDWR))
            closing(descriptor)
        }
    }

    func closing(_ descriptor: Int32) {
        #if canImport(Darwin)
            _ = Darwin.close(descriptor)
        #else
            _ = Glibc.close(descriptor)
        #endif
    }
#endif
