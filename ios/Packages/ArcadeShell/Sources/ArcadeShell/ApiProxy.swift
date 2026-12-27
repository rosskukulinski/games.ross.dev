import Foundation

/// Forwards the leaderboard API to the live site. It is the only thing the app
/// uses the network for (multiplayer sockets go straight from the page).
///
/// Going through the scheme handler keeps the pages same-origin with `/api`, so
/// neither they nor the server need to know the app exists.
public struct ApiProxy: Sendable {
    public static let defaultHost = "games.ross.dev"

    let host: String
    let session: URLSession

    /// - Parameter host: overrides the live site, for testing. Blank means default.
    public init(host: String? = nil, session: URLSession = ApiProxy.makeSession()) {
        let host = host?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.host = host.isEmpty ? Self.defaultHost : host
        self.session = session
    }

    public static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        // A player is waiting on the "Post" button, so give up well before the
        // default minute.
        config.timeoutIntervalForRequest = 15
        return URLSession(configuration: config)
    }

    /// Whether a request goes to the network. Everything else is in the bundle.
    public static func handles(_ url: URL) -> Bool {
        ShellURL.isShell(url) && url.path(percentEncoded: true).hasPrefix("/api/")
    }

    /// Headers that describe the web view's side of the connection. `Origin`
    /// matters most: the API refuses writes from an origin other than its own.
    private static let droppedHeaders: Set = ["host", "origin", "referer", "content-length"]

    func upstreamRequest(for request: URLRequest) -> URLRequest? {
        guard let url = request.url, Self.handles(url),
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: true)
        else { return nil }
        parts.scheme = "https"
        parts.host = host
        guard let upstreamURL = parts.url else { return nil }

        var upstream = URLRequest(url: upstreamURL)
        upstream.httpMethod = request.httpMethod
        for (name, value) in request.allHTTPHeaderFields ?? [:]
        where !Self.droppedHeaders.contains(name.lowercased()) {
            upstream.setValue(value, forHTTPHeaderField: name)
        }
        upstream.httpBody = request.httpBody ?? request.httpBodyStream.map(Self.readAll)
        return upstream
    }

    public func respond(to request: URLRequest) async -> ShellResponse {
        guard let upstream = upstreamRequest(for: request) else { return .text(400, "Bad request") }
        guard let (body, response) = try? await session.data(for: upstream),
            let http = response as? HTTPURLResponse
        else { return Self.offline }
        // The body is already decompressed, so its encoding and length headers
        // no longer apply; the type is all the pages read.
        let type = http.value(forHTTPHeaderField: "Content-Type")
        return ShellResponse(
            status: http.statusCode,
            headers: ["Content-Type": type ?? "application/octet-stream", "Cache-Control": "no-store"],
            body: body)
    }

    /// The answer the service worker gives on the website when it is offline,
    /// which every caller already treats as "no leaderboard, keep playing".
    static let offline = ShellResponse(
        status: 503,
        headers: ["Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store"],
        body: Data(#"{"error":"offline","message":"The arcade is offline — scores are unavailable."}"#.utf8))

    private static func readAll(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(contentsOf: buffer[..<count])
        }
    }
}
