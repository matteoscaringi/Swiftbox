import SwiftUI

/// The Settings window: General, Library, Audio and Controller.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "slider.horizontal.3") }
            LibrarySettings().tabItem { Label("Library", systemImage: "music.note.house") }
            AudioSettings().tabItem { Label("Audio", systemImage: "hifispeaker.2") }
            ControllerSettings().tabItem { Label("Controller", systemImage: "dial.medium") }
        }
        .frame(width: 680, height: 560)
    }
}
