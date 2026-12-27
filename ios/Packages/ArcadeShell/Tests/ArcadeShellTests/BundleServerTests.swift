import Foundation
import Testing

@testable import ArcadeShell

@Suite("Serving the bundle")
struct BundleServerTests {
    let site = try! TestSite([
        "index.html": "landing",
        "phase-10/index.html": "phase 10",
        "phase-10/assets/app.js": "js",
        "song.mp3": "0123456789",
        "car.glb": "glb",
        "manifest.webmanifest": "{}",
        "mystery.xyz": "?",
        "with space.png": "png",
        "empty.wav": "",
        "sw.js": "worker",
        "no-index/readme.txt": "x",
    ])

    func get(_ path: String, range: String? = nil, method: String = "GET") -> ShellResponse {
        var request = URLRequest(url: URL(string: "arcade://app\(path)")!)
        request.httpMethod = method
        request.setValue(range, forHTTPHeaderField: "Range")
        return site.server.respond(to: request)
    }

    @Test("A directory serves its index.html", arguments: ["/phase-10/", "/phase-10", "/phase-10/index.html"])
    func directory(path: String) {
        let response = get(path)
        #expect(response.status == 200)
        #expect(response.headers["Content-Type"] == "text/html; charset=utf-8")
        #expect(response.body == Data("phase 10".utf8))
    }

    @Test func rootAndQuery() {
        #expect(get("/").body == Data("landing".utf8))
        #expect(get("/?game=ojoj#top").body == Data("landing".utf8))
    }

    @Test(
        "Content types",
        arguments: [
            ("/phase-10/assets/app.js", "text/javascript; charset=utf-8"),
            ("/song.mp3", "audio/mpeg"),
            ("/car.glb", "model/gltf-binary"),
            ("/manifest.webmanifest", "application/manifest+json"),
            ("/mystery.xyz", "application/octet-stream"),
        ])
    func contentType(path: String, type: String) {
        #expect(get(path).headers["Content-Type"] == type)
    }

    @Test func encodedNames() {
        #expect(get("/with%20space.png").status == 200)
    }

    @Test("Missing files", arguments: ["/nope", "/phase-10/nope.js", "/no-index/", "/no-index", "/song.mp3/"])
    func missing(path: String) {
        #expect(get(path).status == 404)
    }

    @Test("The service worker is never served", arguments: ["/sw.js", "/s%77.js", "/sw.js?v=1"])
    func serviceWorker(path: String) {
        #expect(get(path).status == 404)
    }

    @Test(
        "Paths cannot leave the site",
        arguments: [
            "/../secret.txt", "/phase-10/../../secret.txt", "/%2e%2e/secret.txt", "/..%2fsecret.txt",
            "/phase-10/%2E%2E/%2E%2E/secret.txt", "/%252e%252e/secret.txt", "/secret.txt%00.html",
        ])
    func traversal(path: String) {
        #expect(site.server.file(forPath: path) == nil)
        #expect(get(path).status == 404)
    }

    @Test func otherHostsAndMethodsAreRefused() {
        #expect(site.server.respond(to: URLRequest(url: URL(string: "arcade://other/")!)).status == 404)
        #expect(get("/", method: "POST").status == 405)
    }

    @Test func wholeFile() {
        let response = get("/song.mp3")
        #expect(response.status == 200)
        #expect(response.headers["Accept-Ranges"] == "bytes")
        #expect(response.headers["Content-Length"] == "10")
        #expect(get("/empty.wav").status == 200)
    }

    @Test func headHasNoBody() {
        let response = get("/song.mp3", method: "HEAD")
        #expect(response.headers["Content-Length"] == "10")
        #expect(response.body.isEmpty)
    }

    @Test(
        "Ranges",
        arguments: [
            ("bytes=0-1", "01", "bytes 0-1/10"),
            ("bytes=4-", "456789", "bytes 4-9/10"),
            ("bytes=-3", "789", "bytes 7-9/10"),
            ("bytes=-100", "0123456789", "bytes 0-9/10"),
            ("bytes=8-100", "89", "bytes 8-9/10"),
            ("bytes=8-99999999999999999999", "89", "bytes 8-9/10"),
        ])
    func ranges(header: String, body: String, contentRange: String) {
        let response = get("/song.mp3", range: header)
        #expect(response.status == 206)
        #expect(response.headers["Content-Range"] == contentRange)
        #expect(response.headers["Content-Length"] == String(body.utf8.count))
        #expect(response.headers["Content-Type"] == "audio/mpeg")
        #expect(response.body == Data(body.utf8))
    }

    @Test(
        "Unsatisfiable ranges",
        arguments: ["bytes=10-", "bytes=100-", "bytes=5-2", "bytes=-0", "bytes=-", "bytes=99999999999999999999-"])
    func unsatisfiable(header: String) {
        let response = get("/song.mp3", range: header)
        #expect(response.status == 416)
        #expect(response.headers["Content-Range"] == "bytes */10")
        #expect(response.body.isEmpty)
    }

    @Test("Range forms we don't support get the whole file", arguments: ["bytes=0-1,4-5", "items=0-1", "junk"])
    func ignoredRanges(header: String) {
        #expect(get("/song.mp3", range: header).status == 200)
    }

    @Test func rangeOnEmptyFile() {
        #expect(get("/empty.wav", range: "bytes=0-").status == 416)
    }

    /// The website's own server is the reference for what types the games need.
    @Test func typesMatchPagesServer() throws {
        let source = try String(
            contentsOf: URL(filePath: #filePath).appending(path: "../../../../../../scripts/pages-server.js").standardized,
            encoding: .utf8)
        let block = try #require(source.firstMatch(of: /const TYPES = \{(.*?)\};/.dotMatchesNewlines())).1
        let types = block.matches(of: /'\.(\w+)': '([^']+)'/).map { (String($0.1), String($0.2)) }
        #expect(Dictionary(uniqueKeysWithValues: types) == BundleServer.types)
    }
}
