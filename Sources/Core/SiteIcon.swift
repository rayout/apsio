import Foundation

/// Requested explicitly in the link editor. Never send the page path, query or fragment,
/// consult another icon provider, follow a redirect or reuse browser credentials.
enum SiteIcon {
    static func origin(for text: String) -> URL? {
        guard let url = BoardSite.url(text), url.scheme?.lowercased() == "https",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.path = "/favicon.ico"
        parts.query = nil
        parts.fragment = nil
        return parts.url
    }

    private final class Direct: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static func fetch(_ url: URL) async throws -> FolderPicture {
        let failure = Issue(.boardIconError)
        guard origin(for: url.absoluteString) == url else { throw failure }
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 8
        let client = URLSession(configuration: config)
        defer { client.invalidateAndCancel() }
        let (stream, response) = try await client.bytes(from: url, delegate: Direct())
        let limit = 524_288
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, http.expectedContentLength <= limit else { throw failure }
        var bytes = Data()
        for try await byte in stream {
            guard bytes.count < limit else { throw failure }
            bytes.append(byte)
        }
        try Task.checkCancellation()
        return try FolderPicture(data: bytes, website: true)
    }
}
