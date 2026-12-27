import ArcadeShell
import SwiftUI

/// Tells a grown-up that this build is about to stop launching. Native, so it
/// shows even if the page behind it doesn't load.
struct ExpiryBanner: View {
    let info: BuildInfo

    @Environment(\.scenePhase) private var scenePhase
    @State private var warning: String?
    @State private var dismissed = false

    var body: some View {
        Group {
            if let warning, !dismissed {
                HStack(spacing: 12) {
                    Text(warning)
                    if let url = info.updateURL { Link("Update", destination: url).bold() }
                    // It sits over the game for up to three weeks, so it has to
                    // get out of the way. It comes back on the next launch.
                    Button("Dismiss", systemImage: "xmark") { dismissed = true }
                        .labelStyle(.iconOnly)
                }
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255), in: .capsule)
                .shadow(radius: 6, y: 2)
                .padding(8)
            }
        }
        // The app can stay in memory for days, so look again each time it's opened.
        .onChange(of: scenePhase, initial: true) { warning = info.expiryWarning() }
    }
}
