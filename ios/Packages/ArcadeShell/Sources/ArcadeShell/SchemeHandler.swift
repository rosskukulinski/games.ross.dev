import WebKit

/// Answers every `arcade://` request the web view makes, from the bundle or,
/// for `/api/`, from the live site.
@MainActor
public final class SchemeHandler: NSObject, WKURLSchemeHandler {
    private let server: BundleServer
    private let proxy: ApiProxy
    /// Requests still being answered. WebKit throws an exception if a task it
    /// has stopped is sent anything, so a task leaves here the moment it stops.
    private var running: [ObjectIdentifier: Task<Void, Never>] = [:]

    public init(server: BundleServer, proxy: ApiProxy) {
        self.server = server
        self.proxy = proxy
    }

    public func webView(_ webView: WKWebView, start schemeTask: any WKURLSchemeTask) {
        let id = ObjectIdentifier(schemeTask)
        let request = schemeTask.request
        running[id] = Task { [server, proxy] in
            let response = await Self.answer(request, server: server, proxy: proxy)
            // Stopping cancels on this same actor, so this cannot go stale
            // before the calls below, none of which suspend.
            guard !Task.isCancelled else { return }
            running[id] = nil

            guard let url = request.url,
                let head = HTTPURLResponse(
                    url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                    headerFields: response.headers)
            else { return schemeTask.didFailWithError(URLError(.badURL)) }
            schemeTask.didReceive(head)
            schemeTask.didReceive(response.body)
            schemeTask.didFinish()
        }
    }

    public func webView(_ webView: WKWebView, stop schemeTask: any WKURLSchemeTask) {
        running.removeValue(forKey: ObjectIdentifier(schemeTask))?.cancel()
    }

    /// Off the main actor: files are read synchronously and some are megabytes.
    private nonisolated static func answer(
        _ request: URLRequest, server: BundleServer, proxy: ApiProxy
    ) async -> ShellResponse {
        if let url = request.url, ApiProxy.handles(url) { return await proxy.respond(to: request) }
        return server.respond(to: request)
    }
}

extension WKWebViewConfiguration {
    /// Makes a web view with this configuration able to run the arcade.
    public func installArcadeShell(server: BundleServer, proxy: ApiProxy) {
        setURLSchemeHandler(SchemeHandler(server: server, proxy: proxy), forURLScheme: ShellURL.scheme)
        mediaTypesRequiringUserActionForPlayback = []
        userContentController.addUserScript(
            WKUserScript(source: Self.pageSetup, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }

    /// Tells pages they are running as an installed app, which is what makes
    /// `landing/arcade/home-button.js` draw the way out of a game. Without it a
    /// player who opens a game can never get back to the menu.
    ///
    /// Removing `serviceWorker` is what keeps `landing/offline.js` from offering
    /// to download games that are already here: WebKit exposes it on a custom
    /// scheme in some versions, though a worker could never register.
    ///
    /// The style turns off the long-press selection callout, which otherwise
    /// pops up in the middle of any game that involves holding a finger down.
    private static let pageSetup = """
        Object.defineProperty(navigator, 'standalone', { get: () => true, configurable: true });
        delete Navigator.prototype.serviceWorker;
        (() => {
          const style = document.createElement('style');
          style.textContent =
            'html { -webkit-touch-callout: none; -webkit-user-select: none; }' +
            'input, textarea, [contenteditable] { -webkit-user-select: text; }';
          document.documentElement.append(style);
        })();
        """
}
