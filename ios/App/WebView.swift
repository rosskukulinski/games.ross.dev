import ArcadeShell
import SwiftUI
import WebKit

/// The arcade itself: one full-screen web view on the bundled site.
struct WebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.installArcadeShell(
            server: BundleServer(root: Bundle.main.bundleURL.appending(path: "www")),
            proxy: ApiProxy(host: Bundle.main.object(forInfoDictionaryKey: "ArcadeAPIHost") as? String))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsLinkPreview = false
        // Pages size themselves to the screen and handle the notch in CSS.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        #if DEBUG
            webView.isInspectable = true
        #endif
        webView.load(URLRequest(url: ShellURL.home))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webView(
            _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            if ShellURL.staysInWebView(url) { return decisionHandler(.allow) }
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }

        /// `target="_blank"` to one of our own pages: there is only one window,
        /// so open it here. Outside links never get this far.
        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for action: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            webView.load(action.request)
            return nil
        }

        /// iOS kills the page's process when memory runs short, which leaves a
        /// blank screen and no way to reload it.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.reload()
        }

        // `alert()` and `confirm()` do nothing unless the app draws them, and
        // Dragon Keeper asks before starting over or letting a dragon go.

        func webView(
            _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            present(alert, over: webView, otherwise: completionHandler)
        }

        func webView(
            _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void
        ) {
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            present(alert, over: webView) { completionHandler(false) }
        }

        /// WebKit throws an exception if a dialog is never answered, so one that
        /// can't be shown is answered straight away.
        private func present(_ alert: UIAlertController, over webView: WKWebView, otherwise: () -> Void) {
            guard let presenter = webView.window?.rootViewController, presenter.presentedViewController == nil
            else { return otherwise() }
            presenter.present(alert, animated: true)
        }
    }
}
