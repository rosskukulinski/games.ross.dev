import Foundation
import Testing

@testable import ArcadeShell

@Suite("Build expiry")
struct BuildInfoTests {
    static let expiry = ISO8601DateFormatter().date(from: "2027-06-30T12:00:00Z")!

    /// Shaped like the real thing: a plist in the clear, wrapped in binary CMS.
    static let profile: Data = {
        let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>CreationDate</key><date>2026-06-30T12:00:00Z</date>
            <key>ExpirationDate</key><date>2027-06-30T12:00:00Z</date>
            <key>Name</key><string>Example</string>
            </dict></plist>
            """
        return Data([0x30, 0x82, 0xFF, 0x00]) + Data(plist.utf8) + Data([0xA0, 0x00, 0xFE])
    }()

    @Test func readsTheExpiryDate() {
        #expect(BuildInfo(profile: Self.profile, otaHost: nil).expiresAt == Self.expiry)
    }

    @Test func noProfileOrGarbageMeansNoExpiry() {
        for profile in [nil, Data(), Data("nonsense".utf8), Data("</plist><?xml".utf8), Data("<?xml </plist>".utf8)] {
            let info = BuildInfo(profile: profile, otaHost: nil)
            #expect(info.expiresAt == nil)
            #expect(info.expiryWarning() == nil)
        }
        #expect(BuildInfo(bundle: .main).expiresAt == nil)
    }

    @Test(
        "Warning text",
        arguments: [
            (22.0, nil),
            (21.0, "Arcade needs an update in 21 days. Ask a grown-up!"),
            (1.5, "Arcade needs an update in 2 days. Ask a grown-up!"),
            (0.1, "Arcade needs an update in 1 day. Ask a grown-up!"),
            (0.0, "This copy of Arcade needs updating."),
            (-3.0, "This copy of Arcade needs updating."),
        ] as [(Double, String?)])
    func warning(daysLeft: Double, text: String?) {
        let info = BuildInfo(profile: Self.profile, otaHost: nil)
        #expect(info.expiryWarning(now: Self.expiry.addingTimeInterval(-daysLeft * 86_400)) == text)
    }

    @Test func updateLink() {
        #expect(
            BuildInfo(profile: nil, otaHost: "ota.example.com").updateURL?.absoluteString
                == "https://ota.example.com/arcade")
        for host in [nil, "", " ", "$(ARCADE_OTA_HOST)"] {
            #expect(BuildInfo(profile: nil, otaHost: host).updateURL == nil)
        }
    }
}
