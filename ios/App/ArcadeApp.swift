import AVFoundation
import ArcadeShell
import SwiftUI

@main
struct ArcadeApp: App {
    init() {
        // Without this the ring/silent switch mutes every game, and a kid's iPad
        // is nearly always on silent.
        let audio = AVAudioSession.sharedInstance()
        try? audio.setCategory(.playback, mode: .default)
        try? audio.setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            WebView()
                .ignoresSafeArea()
                .overlay(alignment: .top) { ExpiryBanner(info: BuildInfo(bundle: .main)) }
                .statusBarHidden()
        }
    }
}
