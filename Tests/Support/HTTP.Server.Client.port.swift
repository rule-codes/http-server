#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import HTTP
    import HTTP_Server

    extension HTTP.Server.Client {
        package var port: Int {
            var address = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) { pointer in
                unsafe pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { unsafe getsockname(descriptor, $0, &length) }
            }
            return Int(UInt16(bigEndian: address.sin_port))
        }

        package func isLeft() async -> Bool {
            var byte = [UInt8](repeating: 0, count: 1)
            let count = await arrived(into: &byte)
            return count <= 0 || byte[0] == 0
        }
    }
#endif
