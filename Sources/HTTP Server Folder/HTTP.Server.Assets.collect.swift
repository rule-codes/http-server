#if Folder
    import Byte
    public import File_System
    import HTTP
    public import HTTP_Server
    import IANA_Media_Types
    import IETF_RFC_3986
    import IETF_RFC_9110

    extension HTTP.Server.Assets {
        public init(folder: File.Path) throws(Failure) {
            var assets: [HTTP.Server.Asset] = []
            try Self.collect(File.Directory(folder), under: [], into: &assets)
            self.init(assets)
        }

        private static func collect(
            _ directory: File.Directory,
            under segments: [String],
            into assets: inout [HTTP.Server.Asset]
        ) throws(Failure) {
            let entries: [File.Directory.Entry]
            do throws(File.Directory.Contents.Error) {
                entries = try File.Directory.Contents.list(at: directory)
            } catch {
                throw .list(error)
            }
            for entry in entries {
                guard let name = String(entry.name), let location = entry.validPath else { continue }
                guard !name.hasPrefix(".") || name == ".well-known" else { continue }
                let segment = String(
                    decoding: IETF.RFC.`3986`.percentEncode(name.utf8, allowing: .pathSegment),
                    as: UTF8.self
                )
                switch entry.type {
                case .directory:
                    try collect(File.Directory(location), under: segments + [segment], into: &assets)

                case .file:
                    assets.append(try asset(at: location, named: name, path: segments + [segment]))

                default:
                    continue
                }
            }
        }

        private static func asset(at location: File.Path, named name: String, path segments: [String]) throws(Failure) -> HTTP.Server.Asset {
            let content: [Byte]
            do throws(File.System.Read.Full.Error) {
                content = try File.System.Read.Full.bytes(at: location)
            } catch {
                throw .read(error)
            }
            let path: IETF.RFC.`3986`.URI.Path
            do throws(IETF.RFC.`3986`.URI.Path.Error) {
                path = try IETF.RFC.`3986`.URI.Path(segments: segments)
            } catch {
                throw .path(error)
            }
            return HTTP.Server.Asset(path: path, type: .served(name), content: content)
        }
    }
#endif
