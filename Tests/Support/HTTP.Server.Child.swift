#if Socket && !os(Windows)
    #if canImport(Darwin)
        import Darwin
    #elseif canImport(Glibc)
        import Glibc
    #endif
    import HTTP
    package import HTTP_Server
    package import Kernel
    package import Thread_Event_Stream
    import Stream_Test_Support
    import Testing

    extension HTTP.Server {
        package enum Child {
            static var image: String {
                #if canImport(Darwin)
                    var image = unsafe Dl_info()
                    if unsafe dladdr(#dsohandle, &image) != 0, let name = unsafe image.dli_fname { return unsafe String(cString: name) }
                #endif
                return CommandLine.arguments[0]
            }

            package static func helper(named name: String) -> String? {
                var folder = image.split(separator: "/", omittingEmptySubsequences: false).dropLast()
                while !folder.isEmpty {
                    let path = (folder + [Substring(name)]).joined(separator: "/")
                    if unsafe access(path, X_OK) == 0 { return path }
                    folder = folder.dropLast()
                }
                return nil
            }

            package static func read(_ output: inout Kernel.Descriptor.Reader, into said: inout String, until marker: String) async throws {
                while !said.hasSuffix(marker) {
                    let next = try await Stream.Laws.read(once: &output, maximum: 4096)
                    said += String(decoding: next.bytes.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    guard !next.ended else { return }
                }
            }
        }
    }
#endif
