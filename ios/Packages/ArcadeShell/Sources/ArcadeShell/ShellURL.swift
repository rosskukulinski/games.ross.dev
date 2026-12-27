import Foundation

/// The app's own origin. It must never change: `localStorage` and IndexedDB
/// (saved games, high scores, the player's name) are keyed by it.
public enum ShellURL {
    public static let scheme = "arcade"
    public static let host = "app"
    public static let home = URL(string: "arcade://app/")!

    /// Whether a URL is one of the arcade's own pages.
    public static func isShell(_ url: URL) -> Bool {
        url.scheme?.lowercased() == scheme && url.host()?.lowercased() == host
    }

    /// Whether a navigation belongs in the web view. Everything else is handed
    /// to the system, which opens it in Safari.
    public static func staysInWebView(_ url: URL) -> Bool {
        isShell(url) || ["about", "blob"].contains(url.scheme?.lowercased())
    }
}
