public import HTTP
public import HTTP_Server

extension HTTP.Server {
    /// What every site a product serves shares: the security fields, indexing, caching, its fixed assets, the move from a
    /// host alias to the canonical host, and the client's address behind one proxy.
    public enum Site {}
}
