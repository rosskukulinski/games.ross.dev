import Testing
import WebKit

@testable import ArcadeShell

/// Runs pages in a real web view, to check the assumptions about WebKit that
/// the shell depends on: that a custom scheme is a proper origin, that POST
/// bodies reach the handler, and that pages believe they are installed.
@Suite("In a web view", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct WebViewTests {
    let site = try! TestSite([
        "index.html": "<!doctype html><title>home</title>",
        "game/index.html": """
            <!doctype html><title>game</title>
            <script defer src="/arcade/shared.js"></script>
            <script type="module" src="./main.js"></script>
            """,
        "game/main.js": "import { n } from './dep.js'; window.moduleRan = n;",
        "game/dep.js": "export const n = 42;",
        "arcade/shared.js": "window.sharedRan = true;",
        "song.mp3": "0123456789",
        "sw.js": "",
    ])

    func open(_ path: String, apiHost: String = "api.test") async throws -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.installArcadeShell(
            server: site.server, proxy: ApiProxy(host: apiHost, session: StubNetwork.session))
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), configuration: config)
        webView.load(URLRequest(url: ShellURL.home.appending(path: path)))
        while try await webView.evaluateJavaScript("location.protocol + document.readyState") as? String
            != "arcade:complete"
        {
            try await Task.sleep(for: .milliseconds(20))
        }
        return webView
    }

    func run(_ script: String, in webView: WKWebView) async throws -> String? {
        try await webView.callAsyncJavaScript(script, contentWorld: .page) as? String
    }

    @Test func absoluteAndModuleScriptsLoad() async throws {
        let page = try await open("game/")
        #expect(try await run("return `${sharedRan} ${moduleRan}`", in: page) == "true 42")
    }

    @Test func storageWorks() async throws {
        let page = try await open("")
        #expect(try await run("localStorage.setItem('a', 'b'); return localStorage.getItem('a')", in: page) == "b")
        let opened = """
            return await new Promise((resolve) => {
              const request = indexedDB.open('saves');
              request.onsuccess = () => resolve('ok');
              request.onerror = () => resolve(String(request.error));
            });
            """
        #expect(try await run(opened, in: page) == "ok")
    }

    @Test func pagesThinkTheyAreInstalledAndHaveNoWorker() async throws {
        let page = try await open("game/")
        #expect(
            try await run("return `${navigator.standalone} ${'serviceWorker' in navigator}`", in: page)
                == "true false")
    }

    @Test func rangeRequests() async throws {
        let script = """
            const r = await fetch('/song.mp3', { headers: { Range: 'bytes=2-4' } });
            return `${r.status} ${r.headers.get('Content-Range')} ${await r.text()}`;
            """
        #expect(try await run(script, in: open("")) == "206 bytes 2-4/10 234")
    }

    @Test func scorePostsReachTheServerWithTheirBody() async throws {
        let script = """
            const r = await fetch('/api/scores', {
              method: 'POST',
              headers: { 'content-type': 'application/json' },
              body: JSON.stringify({ value: 7 }),
            });
            return `${r.status} ${await r.text()}`;
            """
        #expect(
            try await run(script, in: open("game/"))
                == #"429 {"method":"POST","path":"/api/scores","body":"{'value':7}"}"#)
    }

    @Test func offlineLeaderboard() async throws {
        let script = "const r = await fetch('/api/leaderboard'); return `${r.status} ${(await r.json()).error}`"
        #expect(try await run(script, in: open("", apiHost: StubNetwork.offlineHost)) == "503 offline")
    }

    /// Leaving a page mid-load stops its requests; answering one afterwards is
    /// an exception that would take the whole app down.
    @Test func leavingMidRequestIsSafe() async throws {
        let page = try await open("")
        for _ in 0..<20 {
            _ = try await page.evaluateJavaScript("for (let i = 0; i < 20; i++) fetch('/song.mp3?' + i); 0")
            page.load(URLRequest(url: ShellURL.home.appending(path: "game/")))
            try await Task.sleep(for: .milliseconds(5))
        }
        page.stopLoading()
        try await Task.sleep(for: .milliseconds(200))
    }
}

@Suite("Where links open")
struct ShellURLTests {
    @Test(arguments: [
        ("arcade://app/", true),
        ("arcade://app/ojoj/?a=1#b", true),
        ("about:blank", true),
        ("https://games.ross.dev/", false),
        ("arcade://elsewhere/", false),
        ("mailto:someone@example.com", false),
    ])
    func staysInWebView(url: String, stays: Bool) {
        #expect(ShellURL.staysInWebView(URL(string: url)!) == stays)
    }
}
