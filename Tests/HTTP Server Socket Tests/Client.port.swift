#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif

    extension Client {
        var port: Int {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) { pointer in
                unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe getsockname(descriptor, $0, &length) }
            }
            return Int(UInt16(bigEndian: address.sin_port))
        }

        func isLeft() async -> Bool {
            var byte: UInt8 = 0
            while unsafe recv(descriptor, &byte, 1, Int32(MSG_DONTWAIT)) < 0 {
                guard errno == EAGAIN || errno == EWOULDBLOCK else { return true }
                do { try await Task.sleep(for: .milliseconds(5)) } catch { return false }
            }
            return byte == 0
        }
    }
#endif
