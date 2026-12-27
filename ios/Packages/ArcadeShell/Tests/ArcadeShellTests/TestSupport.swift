import Foundation

@testable import ArcadeShell

/// A throwaway site on disk, with a file just outside it that must stay private.
final class TestSite: Sendable {
    private let parent: URL
    let server: BundleServer

    init(_ files: [String: String]) throws {
        parent = FileManager.default.temporaryDirectory.appending(path: "arcade-\(UUID().uuidString)")
        let root = parent.appending(path: "www")
        for (path, contents) in files {
            let file = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: file)
        }
        try Data("secret".utf8).write(to: parent.appending(path: "secret.txt"))
        server = BundleServer(root: root)
    }

    deinit { try? FileManager.default.removeItem(at: parent) }
}

/// Stands in for the internet: echoes each request back as JSON, with an
/// unusual status so a test can tell it really came from here.
final class StubNetwork: URLProtocol {
    static let offlineHost = "offline.test"

    static var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubNetwork.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, url.host() != Self.offlineHost else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        // URLSession hands protocols the body as a stream.
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
                body.append(contentsOf: buffer[..<count])
            }
        }
        let quoted = String(decoding: body, as: UTF8.self).replacing("\"", with: "'")
        let answer = #"{"method":"\#(request.httpMethod!)","path":"\#(url.path())","body":"\#(quoted)"}"#
        let head = HTTPURLResponse(
            url: url, statusCode: 429, httpVersion: nil,
            headerFields: ["Content-Type": "application/json; charset=utf-8"])!
        client?.urlProtocol(self, didReceive: head, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(answer.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
