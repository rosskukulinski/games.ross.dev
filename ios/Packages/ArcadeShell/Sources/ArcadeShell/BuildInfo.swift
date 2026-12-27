import Foundation

/// When this copy of the app stops launching. Development-signed builds die
/// with their provisioning profile, about a year after they were published.
public struct BuildInfo: Sendable {
    /// Nil in the simulator, which has no profile.
    public let expiresAt: Date?
    /// The install page, when the build was configured with an OTA host.
    public let updateURL: URL?

    static let warningDays = 21

    public init(bundle: Bundle) {
        self.init(
            profile: bundle.url(forResource: "embedded", withExtension: "mobileprovision")
                .flatMap { try? Data(contentsOf: $0) },
            otaHost: bundle.object(forInfoDictionaryKey: "ArcadeOTAHost") as? String)
    }

    init(profile: Data?, otaHost: String?) {
        expiresAt = profile.flatMap(Self.expirationDate)
        let host = otaHost?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        updateURL = host.isEmpty || host.hasPrefix("$(") ? nil : URL(string: "https://\(host)/arcade")
    }

    /// The banner text, or nil while the build has plenty of life left.
    public func expiryWarning(now: Date = Date()) -> String? {
        guard let expiresAt else { return nil }
        // Rounded up, so the last day reads "in 1 day" and not "expired".
        let days = Int((expiresAt.timeIntervalSince(now) / 86_400).rounded(.up))
        if days > Self.warningDays { return nil }
        if days <= 0 { return "This copy of Arcade needs updating." }
        return "Arcade needs an update in \(days) day\(days == 1 ? "" : "s"). Ask a grown-up!"
    }

    /// A `.mobileprovision` is a CMS-signed plist whose XML is stored in the clear.
    static func expirationDate(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
            let end = data.range(of: Data("</plist>".utf8), in: start.upperBound..<data.endIndex)
        else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any]
        return plist?["ExpirationDate"] as? Date
    }
}
