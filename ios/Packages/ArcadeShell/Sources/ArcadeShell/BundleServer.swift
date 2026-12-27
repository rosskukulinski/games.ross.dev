import Foundation

/// Serves the built site out of a directory in the app bundle, the way
/// `scripts/pages-server.js` serves `dist/` — minus the redirects, which a
/// custom URL scheme has no use for.
public struct BundleServer: Sendable {
    let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// Keep in step with `TYPES` in `scripts/pages-server.js`.
    static let types = [
        "html": "text/html; charset=utf-8",
        "js": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8",
        "json": "application/json",
        "webmanifest": "application/manifest+json",
        "svg": "image/svg+xml",
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "webp": "image/webp",
        "mp3": "audio/mpeg",
        "wav": "audio/wav",
        "woff2": "font/woff2",
        "glb": "model/gltf-binary",
        "gltf": "model/gltf+json",
        "map": "application/json",
    ]

    static func contentType(for file: URL) -> String {
        types[file.pathExtension.lowercased()] ?? "application/octet-stream"
    }

    /// Answers a request for a page or asset. Reads from disk, so call it off
    /// the main thread.
    public func respond(to request: URLRequest) -> ShellResponse {
        let method = request.httpMethod ?? "GET"
        guard method == "GET" || method == "HEAD" else { return .text(405, "Method not allowed") }

        guard let url = request.url, ShellURL.isShell(url),
            let file = file(forPath: url.path(percentEncoded: true)),
            let handle = try? FileHandle(forReadingFrom: file)
        else { return .text(404, "Not found") }
        defer { try? handle.close() }

        do {
            let size = Int(try handle.seekToEnd())
            var response = ShellResponse(
                status: 200,
                headers: ["Content-Type": Self.contentType(for: file), "Accept-Ranges": "bytes"])
            var bytes = 0..<size

            switch ByteRange.parse(request.value(forHTTPHeaderField: "Range"), size: size) {
            case .whole:
                break
            case .part(let part):
                bytes = part
                response.status = 206
                response.headers["Content-Range"] = "bytes \(part.lowerBound)-\(part.upperBound - 1)/\(size)"
            case .unsatisfiable:
                return ShellResponse(status: 416, headers: ["Content-Range": "bytes */\(size)"])
            }

            response.headers["Content-Length"] = String(bytes.count)
            if method == "GET" {
                try handle.seek(toOffset: UInt64(bytes.lowerBound))
                response.body = try handle.read(upToCount: bytes.count) ?? Data()
            }
            return response
        } catch {
            return .text(500, "Could not read file")
        }
    }

    /// The file a percent-encoded URL path names, or nil when there is none.
    /// A directory, with or without its trailing slash, means its `index.html`.
    func file(forPath path: String) -> URL? {
        // Decode exactly once and check the result, so that an encoded `..` or
        // an encoded slash is judged by what the file system would see.
        guard let decoded = path.removingPercentEncoding, !decoded.contains("\0") else { return nil }
        let parts = decoded.split(separator: "/")
        guard !parts.contains(".."), !parts.contains(".") else { return nil }

        // Offline play is built in here; a service worker must never register.
        guard parts.last != "sw.js" else { return nil }

        var file = root
        for part in parts { file.append(path: String(part), directoryHint: .notDirectory) }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false), isDirectory: &isDirectory)
        else { return nil }
        if !isDirectory.boolValue { return decoded.hasSuffix("/") ? nil : file }

        file.append(path: "index.html", directoryHint: .notDirectory)
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false), isDirectory: &isDirectory),
            !isDirectory.boolValue
        else { return nil }
        return file
    }
}

/// A `Range` header applied to a file. WebKit asks for audio this way and
/// rejects a plain 200 in reply. Same rules as `rangeResponse` in
/// `scripts/sw-template.js`, including ignoring forms it doesn't understand.
enum ByteRange: Equatable {
    case whole
    case part(Range<Int>)
    case unsatisfiable

    static func parse(_ header: String?, size: Int) -> ByteRange {
        guard let match = header?.wholeMatch(of: /bytes=([0-9]*)-([0-9]*)/) else { return .whole }
        // All digits, so the only way Int() fails is a number too big for it.
        let first = match.1.isEmpty ? nil : Int(match.1) ?? .max
        let last = match.2.isEmpty ? nil : Int(match.2) ?? .max

        let start: Int
        let end: Int
        if let first {
            start = first
            end = min(last ?? .max, size - 1)
        } else {
            // Suffix form, `bytes=-500`: the final 500 bytes.
            start = max(0, size - (last ?? 0))
            end = size - 1
        }
        guard start < size, start <= end else { return .unsatisfiable }
        return .part(start..<end + 1)
    }
}
