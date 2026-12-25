#if Folder
    public import File_System
    public import HTTP
    public import HTTP_Server
    public import IETF_RFC_3986

    extension HTTP.Server.Assets {
        public enum Failure: Swift.Error, Equatable {
            case list(File.Directory.Contents.Error)
            case read(File.System.Read.Full.Error)
            case path(IETF.RFC.`3986`.URI.Path.Error)
        }
    }
#endif
