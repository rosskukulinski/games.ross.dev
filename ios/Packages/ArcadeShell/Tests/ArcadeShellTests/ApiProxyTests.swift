import Foundation
import Testing

@testable import ArcadeShell

@Suite("Proxying the leaderboard API")
struct ApiProxyTests {
    @Test(
        "Only /api/ goes to the network",
        arguments: [
            ("arcade://app/api/scores", true),
            ("arcade://app/api/scores/ojoj?limit=5", true),
            ("arcade://app/", false),
            ("arcade://app/apiary/", false),
            ("arcade://app/arcade/arcade.js", false),
            ("arcade://app/ojoj/api/scores", false),
            ("https://games.ross.dev/api/scores", false),
        ])
    func classification(url: String, proxied: Bool) {
        #expect(ApiProxy.handles(URL(string: url)!) == proxied)
    }

    @Test func forwardsTheRequest() throws {
        var request = URLRequest(url: URL(string: "arcade://app/api/scores/neon%20bricks?limit=5&x=%26")!)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("arcade://app", forHTTPHeaderField: "Origin")
        request.setValue("arcade://app/ojoj/", forHTTPHeaderField: "Referer")
        request.setValue("app", forHTTPHeaderField: "Host")

        let upstream = try #require(ApiProxy().upstreamRequest(for: request))
        #expect(upstream.url?.absoluteString == "https://games.ross.dev/api/scores/neon%20bricks?limit=5&x=%26")
        #expect(upstream.httpMethod == "POST")
        #expect(upstream.httpBody == Data("{}".utf8))
        #expect(upstream.allHTTPHeaderFields == ["Content-Type": "application/json"])
    }

    @Test func forwardsAStreamedBody() throws {
        let body = Data(repeating: 7, count: 40_000)
        var request = URLRequest(url: URL(string: "arcade://app/api/scores")!)
        request.httpMethod = "POST"
        request.httpBodyStream = InputStream(data: body)
        #expect(try #require(ApiProxy().upstreamRequest(for: request)).httpBody == body)
    }

    @Test func hostOverride() {
        #expect(ApiProxy(host: "preview.example.com").host == "preview.example.com")
        #expect(ApiProxy(host: " ").host == ApiProxy.defaultHost)
    }

    @Test func relaysTheAnswer() async {
        let proxy = ApiProxy(host: "relay.test", session: StubNetwork.session)
        let response = await proxy.respond(to: URLRequest(url: URL(string: "arcade://app/api/x")!))
        #expect(response.status == 429)
        #expect(response.headers["Content-Type"] == "application/json; charset=utf-8")
        #expect(response.body == Data(#"{"method":"GET","path":"/api/x","body":""}"#.utf8))
    }

    @Test func offlineIsA503TheClientUnderstands() async throws {
        let proxy = ApiProxy(host: StubNetwork.offlineHost, session: StubNetwork.session)
        let response = await proxy.respond(to: URLRequest(url: URL(string: "arcade://app/api/scores")!))
        #expect(response.status == 503)
        let json = try #require(JSONSerialization.jsonObject(with: response.body) as? [String: String])
        #expect(json["error"] == "offline")
    }
}
